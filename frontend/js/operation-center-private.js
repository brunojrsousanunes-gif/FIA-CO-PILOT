import { SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY } from './supabase-public-config.js';
import { createSupabaseBrowserClient } from './supabase-browser-client.js?v=auth-logout-v1';

const $=(selector,root=document)=>root.querySelector(selector);
const $$=(selector,root=document)=>[...root.querySelectorAll(selector)];
const state={accessToken:'',refreshToken:'',expiresAt:0,user:null,operations:[],realOperations:[],selected:null,detail:null,memberships:[],accessRequests:[],businessRequests:[],businessRegistrationAvailable:false,ceoBusinessRequests:[],soloFirstOrganizations:[],soloFirstOperations:[],selectedSoloOperation:null,syntheticOrganizations:[],partnerSearchResults:{seller:[],carrier:[],buyer:[]},ceoAuthorityCandidates:[],platformTeamCandidates:[],platformOperationsOverview:[]};
const PILOT_DEMO_CODES = new Set(['SYN-NARINO','SYN-RECALVO','SYN-AGRICOLA-MORENO']);
const ui={auth:$('[data-auth]'),app:$('[data-private-app]'),form:$('[data-login-form]'),email:$('[data-email]'),password:$('[data-password]'),registerForm:$('[data-register-form]'),registerName:$('[data-register-name]'),registerEmail:$('[data-register-email]'),registerPassword:$('[data-register-password]'),registerCompany:$('[data-register-company]'),accessRequest:$('[data-access-request]'),accessRequestForm:$('[data-access-request-form]'),accessName:$('[data-access-name]'),accessCompany:$('[data-access-company]'),accessState:$('[data-access-state]'),accessRequestState:$('[data-access-request-state]'),businessRegistration:$('[data-business-registration]'),businessRegistrationForm:$('[data-business-registration-form]'),businessRequestState:$('[data-business-request-state]'),businessLegalName:$('[data-business-legal-name]'),businessTradeName:$('[data-business-trade-name]'),businessCountry:$('[data-business-country]'),businessTaxLast4:$('[data-business-tax-last4]'),businessContactName:$('[data-business-contact-name]'),businessPhone:$('[data-business-phone]'),businessWebsite:$('[data-business-website]'),ceoBusinessQueue:$('[data-ceo-business-queue]'),ceoBusinessRequests:$('[data-ceo-business-requests]'),message:$('[data-private-message]'),identity:$('[data-identity]'),list:$('[data-operation-list]'),refresh:$('[data-refresh]'),logout:$('[data-logout]'),detail:$('[data-operation-detail]'),createForm:$('[data-operation-create-form]'),soloFirst:$('[data-solo-first]'),soloCreateForm:$('[data-solo-create]'),soloOwnerOrg:$('[data-solo-owner-org]'),soloMessage:$('[data-solo-first-message]'),soloOperationList:$('[data-solo-operation-list]'),soloWorkspace:$('[data-solo-operation-workspace]'),soloInviteForm:$('[data-solo-invite]'),soloInviteRole:$('[data-solo-invite-role]'),soloInviteOutput:$('[data-solo-invite-output]'),soloInviteUrl:$('[data-solo-invite-url]'),soloInvitePin:$('[data-solo-invite-pin]'),soloInvitations:$('[data-solo-invitations]'),soloEvents:$('[data-solo-events]'),soloEvidence:$('[data-solo-evidence]'),realOperationList:$('[data-real-operation-list]'),realOperationCreateForm:$('[data-real-operation-create-form]'),realOperationCreateMessage:$('[data-real-operation-create-message]'),ceoAuthorityPanel:$('[data-ceo-authority-panel]'),ceoAuthorityForm:$('[data-ceo-authority-form]'),ceoAuthorityOrganization:$('[data-ceo-authority-organization]'),ceoAuthorityUser:$('[data-ceo-authority-user]'),ceoAuthorityState:$('[data-ceo-authority-state]'),ceoAuthorityCandidatesHost:$('[data-ceo-authority-candidates]'),platformTeamPanel:$('[data-platform-team-panel]'),platformTeamForm:$('[data-platform-team-form]'),platformTeamUser:$('[data-platform-team-user]'),platformTeamList:$('[data-platform-team-list]'),platformTeamState:$('[data-platform-team-state]'),platformOperationsPanel:$('[data-platform-operations-panel]'),platformOperationsList:$('[data-platform-operations-list]')};
const supabase=createSupabaseBrowserClient({url:SUPABASE_URL,publishableKey:SUPABASE_PUBLISHABLE_KEY,getAccessToken:()=>state.accessToken});
let refreshPromise=null;
const pendingRequestKeys=new Map();
async function getPendingRequestKey(scope,payload){
 const digest=await crypto.subtle.digest('SHA-256',new TextEncoder().encode(JSON.stringify({userId:state.user?.id||null,payload})));
 const fingerprint=Array.from(new Uint8Array(digest),value=>value.toString(16).padStart(2,'0')).join('');
 const storageKey=`fia_pending_request:${scope}:${fingerprint}`;
 let key=pendingRequestKeys.get(storageKey)||'';
 if(!key){try{key=sessionStorage.getItem(storageKey)||'';}catch{}}
 if(!key)key=crypto.randomUUID();
 pendingRequestKeys.set(storageKey,key);
 try{sessionStorage.setItem(storageKey,key);}catch{}
 return {key,storageKey};
}
function clearPendingRequestKey(storageKey){
 pendingRequestKeys.delete(storageKey);
 try{sessionStorage.removeItem(storageKey);}catch{}
}

function setMessage(text,type=''){ui.message.textContent=text;ui.message.className=type;}
const money=cents=>cents==null?'Pendiente':new Intl.NumberFormat('es-ES',{style:'currency',currency:'EUR'}).format(Number(cents)/100);
const line=(strong,small='')=>{const p=document.createElement('p'),b=document.createElement('strong');b.textContent=strong;p.append(b);if(small){const span=document.createElement('span');span.className='muted';span.textContent=` · ${small}`;p.append(span);}return p;};

function clearSession(){state.accessToken='';state.refreshToken='';state.expiresAt=0;refreshPromise=null;state.user=null;state.operations=[];state.realOperations=[];state.selected=null;state.detail=null;state.memberships=[];state.accessRequests=[];state.syntheticOrganizations=[];state.businessRequests=[];state.businessRegistrationAvailable=false;state.ceoBusinessRequests=[];state.ceoAuthorityCandidates=[];state.partnerSearchResults={seller:[],carrier:[],buyer:[]};if(ui.ceoBusinessQueue)ui.ceoBusinessQueue.hidden=true;if(ui.ceoAuthorityPanel)ui.ceoAuthorityPanel.hidden=true;state.platformOperationsOverview=[];if(ui.platformOperationsPanel)ui.platformOperationsPanel.hidden=true;ui.platformOperationsList?.replaceChildren();if(ui.platformTeamPanel)ui.platformTeamPanel.hidden=true;state.platformTeamCandidates=[];state.soloFirstOrganizations=[];state.soloFirstOperations=[];state.selectedSoloOperation=null;inventory.items=[];inventory.reservations=[];if(inventoryHost)inventoryHost.hidden=true;ui.password.value='';if(ui.soloInviteOutput)ui.soloInviteOutput.hidden=true;if(ui.soloWorkspace)ui.soloWorkspace.hidden=true;if(ui.createForm?.closest('[data-operation-create]'))ui.createForm.closest('[data-operation-create]').hidden=true;render();}
async function logout(){
 const hasSession=Boolean(state.accessToken),remoteRequest=hasSession?supabase.signOut():null;
 clearSession();
 if(!hasSession){setMessage('Sesión local cerrada.','success');return;}
 setMessage('Sesión cerrada en este dispositivo; comprobando revocación remota…');
 try{await remoteRequest;setMessage('Sesión cerrada; revocación remota confirmada.','success');}
 catch{setMessage('Sesión cerrada en este dispositivo; no se pudo confirmar la revocación remota.','error');}
}
function saveSession(payload){
 if(!payload?.access_token||!payload?.refresh_token||!payload?.user?.id)throw new Error('AUTH_SESSION_INCOMPLETE');
 state.accessToken=payload.access_token;state.refreshToken=payload.refresh_token;
 state.expiresAt=Date.now()/1000+Number(payload.expires_in||3600);state.user=payload.user;
}
async function refreshSession(){
 const oldRefreshToken=state.refreshToken;
 if(!oldRefreshToken)throw new Error('SESSION_REFRESH_UNAVAILABLE');
 if(!refreshPromise){
  refreshPromise=(async()=>{
   const response=await fetch(`${SUPABASE_URL}/auth/v1/token?grant_type=refresh_token`,{
    method:'POST',headers:{apikey:SUPABASE_PUBLISHABLE_KEY,'Content-Type':'application/json'},
    body:JSON.stringify({refresh_token:oldRefreshToken}),cache:'no-store',credentials:'omit'
   });
   const payload=await response.json().catch(()=>({}));
   if(!response.ok){const error=new Error(payload.msg||payload.message||payload.error_description||'SESSION_REFRESH_FAILED');error.code='SESSION_REFRESH_FAILED';throw error;}
   if(state.refreshToken!==oldRefreshToken)throw new Error('SESSION_CLOSED');
   saveSession(payload);
  })();
 }
 const pending=refreshPromise;
 try{await pending;}finally{if(refreshPromise===pending)refreshPromise=null;}
}
async function api(path,options={}){
 if(!state.accessToken)throw new Error('AUTH_REQUIRED');
 try{
  if(state.expiresAt-Date.now()/1000<60)await refreshSession();
  try{return await supabase.request(path,options);}
  catch(error){
   if(error.status!==401||!state.refreshToken)throw error;
   await refreshSession();
   return supabase.request(path,options);
  }
 }catch(error){
  if(!state.accessToken||error.code==='SESSION_REFRESH_FAILED'||/SESSION_REFRESH|SESSION_CLOSED|AUTH_SESSION_INCOMPLETE/.test(error.message))clearSession();
  throw error;
 }
}

function renderOperationCreate(){
 const form=ui.createForm;if(!form)return;
 const eligible=state.memberships.filter(item=>item.status==='active'&&['ceo','admin','manager'].includes(item.member_role));
 const organizations=state.syntheticOrganizations;
 const fillSelect=(selector,items,label)=>{const node=$(selector);if(!node)return;const previous=node.value;node.replaceChildren();for(const item of items){const option=document.createElement('option');option.value=item.id;option.textContent=label(item);node.append(option);}if(items.some(item=>item.id===previous))node.value=previous;};
 const organizationLabel=item=>item.name+' · '+item.demo_code;
 fillSelect('[data-create-owner]',eligible.map(item=>({id:item.organization_id,name:item.organizations?.name||'Empresa',demo_code:item.organizations?.demo_code||''})),organizationLabel);
 fillSelect('[data-create-seller]',organizations,organizationLabel);
 fillSelect('[data-create-carrier]',organizations,organizationLabel);
 fillSelect('[data-create-buyer]',organizations,organizationLabel);
 const ready=eligible.length>0&&organizations.length>=3;
 form.closest('[data-operation-create]').hidden=!ready;
 const hint=$('[data-create-hint]');
 if(hint)hint.textContent=ready?'Solo se crean expedientes sintéticos. Las empresas deben estar activas y ser distintas.':'Necesitas una membresía activa de CEO, administrador o responsable de zona y tres empresas sintéticas activas.';
}
async function submitOperationDraft(event){
 event.preventDefault();
 const form=event.currentTarget,title=form.elements.title.value.trim(),type=form.elements.operation_type.value;
 const owner=form.elements.owner.value,seller=form.elements.seller.value,carrier=form.elements.carrier.value,buyer=form.elements.buyer.value;
 if(title.length<3||title.length>180){setMessage('El título debe tener entre 3 y 180 caracteres.','error');return;}
 if(new Set([seller,carrier,buyer]).size!==3){setMessage('Selecciona tres empresas distintas para vendedor, transportista y comprador.','error');return;}
 if(![seller,carrier,buyer].includes(owner)){setMessage('La empresa responsable debe ser una de las tres participantes.','error');return;}
 const payload={target_title:title,target_operation_type:type,target_owner_organization:owner,target_seller_organization:seller,target_carrier_organization:carrier,target_buyer_organization:buyer};
 const pending=await getPendingRequestKey('create_synthetic_operation_draft',payload);
 setMessage('Creando expediente tripartito sintético…');
 try{
  const result=await api('/rest/v1/rpc/create_synthetic_operation_draft',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({...payload,request_key:pending.key})});
  const operationId=typeof result==='string'?result:result?.id||result?.create_synthetic_operation_draft;
  if(!operationId)throw new Error('DRAFT_CREATION_NO_OPERATION_ID');
  clearPendingRequestKey(pending.storageKey);
  form.elements.title.value='';
  await loadOperations();
  const created=state.operations.find(item=>item.id===operationId);
  if(created)await loadDetail(created);
  setMessage('Expediente creado en estado pendiente de aceptación. No se han enviado invitaciones externas.','success');
 }catch(error){setMessage('No se pudo crear el expediente: '+(error.message||error.code)+'.','error');}
}

function renderOperations(){ui.list.replaceChildren();if(!state.operations.length){ui.list.append(line('No hay operaciones visibles','Las cuentas ficticias todavía deben asignarse a usuarios autorizados.'));return;}for(const operation of state.operations){const item=document.createElement('li');item.tabIndex=0;item.append(line(operation.reference,`${operation.title} · ${operation.status} · versión ${operation.version}`));item.addEventListener('click',()=>loadDetail(operation));item.addEventListener('keydown',event=>{if(event.key==='Enter'||event.key===' '){event.preventDefault();loadDetail(operation);}});ui.list.append(item);}}
function renderAccessState(){
 ui.accessState.replaceChildren();
 const pilotMembership=state.memberships.find(item=>item.status==='active'&&item.member_role==='member'&&PILOT_DEMO_CODES.has(item.organizations?.demo_code));
 if(pilotMembership){
  ui.accessRequest.hidden=true;
  ui.accessState.append(line('Acceso piloto temporal activo',pilotMembership.organizations?.name||'La autorización está limitada a la empresa aprobada.'));
  return;
 }
 ui.accessRequest.hidden=false;
 const latestRequest=state.accessRequests.find(item=>PILOT_DEMO_CODES.has(item.organizations?.demo_code));
 ui.accessRequestState.textContent='';
 if(latestRequest?.status==='pending'){
  ui.accessRequestForm.hidden=true;
  ui.accessRequestState.textContent='Solicitud pendiente de revisión. No tienes acceso operativo hasta que se apruebe una concesión temporal.';
  ui.accessState.append(line('Solicitud piloto pendiente','La aprobación todavía no se ha concedido.'));
  return;
 }
 ui.accessRequestForm.hidden=false;
 if(latestRequest?.status==='rejected'){
  ui.accessRequestState.textContent='La solicitud anterior fue rechazada. Puedes enviar una nueva solicitud con información corregida.';
  ui.accessState.append(line('Solicitud anterior no aprobada','Puedes volver a solicitar acceso.'));
 }else if(latestRequest?.status==='approved'){
  ui.accessRequestState.textContent='La solicitud anterior figura como aprobada, pero no hay una concesión temporal activa. Puedes solicitar una nueva revisión.';
  ui.accessState.append(line('Sin concesión piloto activa','La membresía temporal no está activa.'));
 }else{
  ui.accessRequestState.textContent='Selecciona una de las tres empresas sintéticas autorizadas. El envío no concede acceso automáticamente.';
  ui.accessState.append(line('Cuenta sin acceso piloto','Solicita acceso para una empresa de prueba.'));
 }
}
function render(){const signedIn=Boolean(state.accessToken&&state.user);ui.auth.hidden=signedIn;ui.app.hidden=!signedIn;ui.identity.textContent=signedIn?state.user.email||state.user.id:'';if(!signedIn){ui.detail.hidden=true;ui.accessRequest.hidden=true;if(ui.soloFirst)ui.soloFirst.hidden=true;}else{renderAccessState();if(ui.soloFirst)ui.soloFirst.hidden=true;}renderOperations();renderSoloFirstWorkspace();}

async function refreshRealOperation(operationId){
 await loadOperations();
 const updated=state.realOperations.find(item=>item.id===operationId);
 if(updated)await loadDetail(updated);
}

async function loadOperations(){setMessage('Actualizando operaciones sintéticas, tripartitas y modo propietario…');try{const [operations,memberships,accessRequests,syntheticOrganizations]=await Promise.all([api('/rest/v1/operations?select=id,reference,title,status,version,operation_type,parent_operation_id,item_description,updated_at,is_synthetic,created_by,owner_organization_id&is_synthetic=eq.true&order=updated_at.desc&limit=50'),api('/rest/v1/organization_members?select=organization_id,status,member_role,organizations!inner(name,demo_code,is_synthetic,status)&organizations.is_synthetic=eq.true&organizations.status=eq.active&order=created_at.desc'),api('/rest/v1/pilot_access_requests?select=id,status,created_at,updated_at,organizations!inner(name,demo_code,is_synthetic)&organizations.is_synthetic=eq.true&order=created_at.desc&limit=5'),api('/rest/v1/organizations?select=id,name,demo_code,is_synthetic,status&is_synthetic=eq.true&status=eq.active&order=name')]);state.operations=operations.filter(item=>item.is_synthetic===true);state.memberships=memberships;state.accessRequests=accessRequests;state.syntheticOrganizations=syntheticOrganizations.filter(item=>item.is_synthetic===true&&item.status==='active');render();renderOperationCreate();await Promise.all([loadSoloFirstWorkspace(),loadBusinessRegistrationRequests(),loadCeoBusinessRequests(),loadPlatformOperationsOverview()]);const inventoryLoaded=await loadInventory();setMessage(inventoryLoaded?'Acceso, expedientes tripartitos, modo propietario, altas e inventario sincronizados.':'Operaciones cargadas; el inventario no se pudo actualizar.',inventoryLoaded?'success':'error');if(state.selected){const updated=state.operations.find(item=>item.id===state.selected.id);if(updated)await loadDetail(updated);}}catch(error){if(error.status===401)clearSession();setMessage('No se pudieron cargar las operaciones. Revisa la sesión.','error');}}

function renderBusinessRegistration(){
 if(!ui.businessRegistration)return;
 const latest=state.businessRequests[0];
 if(!state.businessRegistrationAvailable){
  ui.businessRegistrationForm.hidden=true;
  ui.businessRequestState.textContent='El backend de altas manuales todavía no está desplegado en este entorno. No introduzcas datos reales aquí.';
  return;
 }
 const pending=state.businessRequests.find(item=>item.status==='pending');
 ui.businessRegistrationForm.hidden=Boolean(pending);
 if(pending){
  ui.businessRequestState.textContent='Solicitud pendiente de revisión CEO · '+pending.company_legal_name+'. La solicitud no concede acceso ni permisos administrativos.';
 }else if(latest?.status==='approved'){
  ui.businessRequestState.textContent='Última empresa aprobada: '+latest.company_legal_name+'. Se creó participación básica; la verificación documental sigue pendiente.';
 }else if(latest?.status==='rejected'){
  ui.businessRequestState.textContent='Última solicitud no aprobada: '+latest.company_legal_name+'. Puedes enviar una nueva solicitud corregida.';
 }else{
  ui.businessRequestState.textContent='No hay solicitudes empresariales pendientes para esta cuenta.';
 }
}

async function loadBusinessRegistrationRequests(){
 if(!ui.businessRegistration)return;
 try{
  state.businessRequests=await api('/rest/v1/business_registration_requests?select=id,company_legal_name,trade_name,status,organization_id,created_at,reviewed_at,review_note&order=created_at.desc&limit=10');
  state.businessRegistrationAvailable=true;
 }catch(error){
  state.businessRequests=[];
  state.businessRegistrationAvailable=false;
 }
 renderBusinessRegistration();
}

function renderCeoBusinessRequests(){
 if(!ui.ceoBusinessQueue||!ui.ceoBusinessRequests)return;
 ui.ceoBusinessRequests.replaceChildren();
 if(!state.ceoBusinessRequests.length){
  ui.ceoBusinessRequests.append(line('No hay solicitudes pendientes.'));
  return;
 }
 state.ceoBusinessRequests.forEach(item=>{
  const card=document.createElement('article');
  card.className='ceo-request-card';
  const heading=document.createElement('h3');
  heading.textContent=item.trade_name?item.trade_name+' · '+item.company_legal_name:item.company_legal_name;
  const details=document.createElement('p');
  details.textContent=[item.requester_email,item.country_code,item.tax_id_last4?'ID termina en '+item.tax_id_last4:'ID no aportado',item.contact_name,item.contact_phone||'',item.website||'',new Date(item.created_at).toLocaleString('es-ES')].filter(Boolean).join(' · ');
  const note=document.createElement('textarea');
  note.maxLength=500;
  note.placeholder='Nota de revisión (opcional; motivo recomendado para rechazar)';
  const actions=document.createElement('div');
  actions.className='ceo-request-actions';
  [['approve','Aprobar empresa'],['reject','Rechazar solicitud']].forEach(([decision,label])=>{
   const button=document.createElement('button');
   button.type='button';
   button.className=decision==='reject'?'danger':'secondary';
   button.textContent=label;
   button.addEventListener('click',()=>reviewBusinessRegistration(item,decision,note.value,button));
   actions.append(button);
  });
  card.append(heading,details,note,actions);
  ui.ceoBusinessRequests.append(card);
 });
}

async function loadCeoBusinessRequests(){
 if(!ui.ceoBusinessQueue)return;
 try{
  const result=await api('/rest/v1/rpc/list_pending_business_registration_requests',{method:'POST',headers:{'Content-Type':'application/json'},body:'{}'});
  state.ceoBusinessRequests=Array.isArray(result)?result:[];
  ui.ceoBusinessQueue.hidden=false;
  renderCeoBusinessRequests();
  await loadCeoAuthorityCandidates();
  await loadPlatformTeamCandidates();
 }catch(error){
  state.ceoBusinessRequests=[];
  ui.ceoBusinessQueue.hidden=true;
  if(ui.ceoAuthorityPanel)ui.ceoAuthorityPanel.hidden=true;
  ui.ceoBusinessRequests.replaceChildren();
 }
}

async function loadCeoAuthorityCandidates(){
 if(!ui.ceoAuthorityPanel)return;
 try{
  const result=await api('/rest/v1/rpc/list_organization_authority_candidates',{method:'POST',headers:{'Content-Type':'application/json'},body:'{}'});
  state.ceoAuthorityCandidates=Array.isArray(result)?result:[];
  ui.ceoAuthorityPanel.hidden=false;
  renderCeoAuthorityCandidates();
 }catch(error){
  state.ceoAuthorityCandidates=[];
  ui.ceoAuthorityPanel.hidden=true;
  ui.ceoAuthorityCandidatesHost?.replaceChildren();
 }
}
function renderCeoAuthorityCandidates(){
 const organizations=ui.ceoAuthorityOrganization,users=ui.ceoAuthorityUser;
 if(!organizations||!users)return;
 const orgMap=new Map();
 state.ceoAuthorityCandidates.forEach(item=>orgMap.set(item.organization_id,item.organization_name));
 const previousOrg=organizations.value;
 organizations.replaceChildren();
 const orgPlaceholder=document.createElement('option');orgPlaceholder.value='';orgPlaceholder.textContent='Selecciona una empresa';organizations.append(orgPlaceholder);
 [...orgMap.entries()].forEach(([id,name])=>{const option=document.createElement('option');option.value=id;option.textContent=name;organizations.append(option);});
 if(orgMap.has(previousOrg))organizations.value=previousOrg;
 const previousUser=users.value;
 users.replaceChildren();
 const userPlaceholder=document.createElement('option');userPlaceholder.value='';userPlaceholder.textContent='Selecciona un miembro activo';users.append(userPlaceholder);
 state.ceoAuthorityCandidates.filter(item=>item.organization_id===organizations.value).forEach(item=>{
  const option=document.createElement('option');option.value=item.user_id;
  option.textContent=`${item.display_name||item.user_email} · ${item.user_email} · ${item.member_role}`;
  users.append(option);
 });
 if([...users.options].some(option=>option.value===previousUser))users.value=previousUser;
 if(ui.ceoAuthorityCandidatesHost){
  ui.ceoAuthorityCandidatesHost.replaceChildren();
  if(!state.ceoAuthorityCandidates.length)ui.ceoAuthorityCandidatesHost.append(line('No hay miembros de empresas aprobadas para revisar.'));
  state.ceoAuthorityCandidates.forEach(item=>ui.ceoAuthorityCandidatesHost.append(line(item.organization_name+' · '+(item.display_name||item.user_email),item.user_email+' · '+item.member_role)));
 }
}
async function submitCeoAuthorityDecision(event){
 event.preventDefault();
 const form=event.currentTarget,data=new FormData(form);
 const organization=String(data.get('organization')||''),user=String(data.get('user')||'');
 const authorityType=String(data.get('authority_type')||''),decision=String(data.get('decision')||'');
 const evidence=String(data.get('evidence_ref')||'').trim();
 const candidate=state.ceoAuthorityCandidates.find(item=>item.organization_id===organization&&item.user_id===user);
 if(!candidate){setMessage('Selecciona un miembro activo de una empresa aprobada.','error');return;}
 if(evidence.length<3||evidence.length>240){setMessage('La referencia de evidencia debe tener entre 3 y 240 caracteres.','error');return;}
 if(decision==='grant'&&candidate.member_role!=='member'){setMessage('Solo se puede designar a un miembro básico. Revoca primero la autoridad anterior si procede.','error');return;}
 if(decision==='revoke'&&candidate.member_role!==(authorityType==='ceo'?'ceo':'manager')){setMessage('La autoridad seleccionada no coincide con el cargo actual del miembro.','error');return;}
 let validUntil=null;
 if(decision==='grant'){
  const date=String(data.get('valid_until')||'');
  if(!date){setMessage('Indica la fecha de caducidad de la autoridad.','error');return;}
  validUntil=new Date(date+'T23:59:59.999Z');
  if(Number.isNaN(validUntil.getTime())||validUntil<=new Date()||validUntil>new Date(Date.now()+365*24*60*60*1000)){setMessage('La vigencia debe terminar dentro de los próximos 365 días.','error');return;}
  validUntil=validUntil.toISOString();
 }
 const payload={target_organization:organization,target_user:user,target_authority_type:authorityType,decision,evidence_ref:evidence,authority_valid_until:validUntil};
 if(!window.confirm(decision==='grant'?'¿Confirmas designar y verificar esta autoridad empresarial hasta la fecha indicada?':'¿Confirmas revocar esta autoridad empresarial?'))return;
 const button=form.querySelector('button[type="submit"]');
 if(button)button.disabled=true;
 try{
  const pending=await getPendingRequestKey('authorize_organization_l3_authority',payload);
  await api('/rest/v1/rpc/authorize_organization_l3_authority',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({...payload,target_request_key:pending.key})});
  clearPendingRequestKey(pending.storageKey);
  form.elements.evidence_ref.value='';
  form.elements.valid_until.value='';
  setMessage(decision==='grant'?'Autoridad empresarial designada y registrada. No se ha concedido administración de plataforma.':'Autoridad revocada y registrada.','success');
  await loadCeoAuthorityCandidates();
 }catch(error){setMessage('No se pudo registrar la decisión del CEO: '+(error.message||error.code),'error');}
 finally{if(button)button.disabled=false;}
}

async function loadPlatformTeamCandidates(){
 if(!ui.platformTeamPanel)return;
 try{
  const result=await api('/rest/v1/rpc/list_platform_team_candidates',{method:'POST',headers:{'Content-Type':'application/json'},body:'{}'});
  state.platformTeamCandidates=Array.isArray(result)?result:[];
  ui.platformTeamPanel.hidden=false;
  renderPlatformTeamCandidates();
 }catch(error){
  state.platformTeamCandidates=[];
  ui.platformTeamPanel.hidden=true;
  ui.platformTeamList?.replaceChildren();
 }
}
async function loadPlatformOperationsOverview(){
 if(!ui.platformOperationsPanel)return;
 try{
  const result=await api('/rest/v1/rpc/list_platform_operations_overview',{method:'POST',headers:{'Content-Type':'application/json'},body:'{}'});
  state.platformOperationsOverview=Array.isArray(result)?result:[];
  ui.platformOperationsPanel.hidden=false;
  renderPlatformOperationsOverview();
 }catch(error){
  state.platformOperationsOverview=[];
  ui.platformOperationsPanel.hidden=true;
  ui.platformOperationsList?.replaceChildren();
 }
}
function renderPlatformOperationsOverview(){
 const host=ui.platformOperationsList;
 if(!host)return;
 host.replaceChildren();
 if(!state.platformOperationsOverview.length){host.append(line('Todavía no hay expedientes empresariales reales.'));return;}
 state.platformOperationsOverview.forEach(item=>{
  const card=document.createElement('article');
  card.className='platform-operation-overview-item';
  const updated=item.updated_at?new Date(item.updated_at).toLocaleString('es-ES'):'Fecha no disponible';
  card.append(line((item.reference||'Expediente')+' · '+(item.title||'Sin título'),(item.status||'Estado pendiente')+' · '+(item.operation_type||'Operación')+' · Actualizado: '+updated));
  const participants=Array.isArray(item.participants)?item.participants:[];
  card.append(line('Empresas participantes',participants.length?participants.map(p=>(p.role||'participante')+': '+(p.company||'Empresa')+' ('+(p.status||'estado pendiente')+')').join(' · '):'Sin participantes registrados'));
  const delivery=item.delivery_confirmed_at?new Date(item.delivery_confirmed_at).toLocaleString('es-ES'):'Pendiente de confirmación del transportista';
  const receipt=item.buyer_receipt_confirmed_at?new Date(item.buyer_receipt_confirmed_at).toLocaleString('es-ES'):'Pendiente de recepción del comprador';
  card.append(line('Entrega',delivery+' · Recepción: '+receipt));
  const open=Number(item.open_incident_count||0),resolved=Number(item.resolved_incident_count||0),blocking=Number(item.blocking_incident_count||0);
  card.append(line('Incidencias',open+' abiertas · '+resolved+' resueltas · '+blocking+' bloqueantes'));
  host.append(card);
 });
}
function renderPlatformTeamCandidates(){
 const select=ui.platformTeamUser;
 if(!select)return;
 const previous=select.value;
 select.replaceChildren();
 const placeholder=document.createElement('option');
 placeholder.value='';
 placeholder.textContent='Selecciona una cuenta con correo verificado';
 select.append(placeholder);
 state.platformTeamCandidates.forEach(item=>{
  const option=document.createElement('option');
  option.value=item.user_id;
  const status=item.membership_status==='active'?' · '+item.role_name+' (activo)':item.membership_status==='revoked'?' · '+item.role_name+' (revocado)':' · sin nombramiento';
  option.textContent=(item.display_name?item.display_name+' · ':'')+item.user_email+status;
  select.append(option);
 });
 if(state.platformTeamCandidates.some(item=>item.user_id===previous))select.value=previous;
 if(ui.platformTeamList){
  ui.platformTeamList.replaceChildren();
  if(!state.platformTeamCandidates.length)ui.platformTeamList.append(line('No hay cuentas con correo verificado. La persona que quieras nombrar primero debe crear su cuenta y verificar el correo.'));
  state.platformTeamCandidates.forEach(item=>{
   const role=item.role_name?item.role_name.replaceAll('_',' '):'Sin nombramiento';
   const status=item.membership_status==='active'?'Activo':item.membership_status==='revoked'?'Revocado':'—';
   ui.platformTeamList.append(line((item.display_name||item.user_email)+' · '+role,status+' · '+item.user_email));
  });
 }
}
async function submitPlatformTeamDecision(event){
 event.preventDefault();
 const form=event.currentTarget,data=new FormData(form);
 const targetUser=String(data.get('user')||'');
 const targetRole=String(data.get('role')||'');
 const decision=String(data.get('decision')||'');
 const reason=String(data.get('reason')||'').trim();
 const candidate=state.platformTeamCandidates.find(item=>item.user_id===targetUser);
 if(!candidate){ui.platformTeamState.textContent='Selecciona una cuenta con correo verificado.';return;}
 if(!['principal_administrator','administrator','staff'].includes(targetRole)||!['grant','revoke'].includes(decision)||reason.length<3||reason.length>240){ui.platformTeamState.textContent='Revisa la función, la decisión y el motivo (3–240 caracteres).';return;}
 if(decision==='grant'&&candidate.membership_status==='active'){ui.platformTeamState.textContent='Esta cuenta ya tiene un nombramiento activo. Revoca primero el anterior si necesitas cambiar su función.';return;}
 if(decision==='revoke'&&(candidate.membership_status!=='active'||candidate.current_role!==targetRole)){ui.platformTeamState.textContent='La cuenta no tiene activa la función seleccionada.';return;}
 const roleLabel=targetRole==='principal_administrator'?'administradora principal':targetRole==='administrator'?'administradora':'personal de apoyo';
 const question=decision==='grant'?'¿Confirmas nombrar a '+candidate.user_email+' como '+roleLabel+' de FIA&CO?':'¿Confirmas revocar la función '+roleLabel+' de '+candidate.user_email+'?';
 if(!window.confirm(question))return;
 const button=form.querySelector('button[type="submit"]');
 if(button)button.disabled=true;
 ui.platformTeamState.textContent='Registrando decisión del CEO…';
 try{
  const payload={target_user:targetUser,target_role:targetRole,decision,reason};
  const pending=await getPendingRequestKey('authorize_platform_team_role',payload);
  await api('/rest/v1/rpc/authorize_platform_team_role',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({...payload,target_request_key:pending.key})});
  clearPendingRequestKey(pending.storageKey);
  form.elements.reason.value='';
  ui.platformTeamState.textContent=decision==='grant'?'Nombramiento registrado y auditado.':'Revocación registrada y auditada.';
  await loadPlatformTeamCandidates();
 }catch(error){
  ui.platformTeamState.textContent='No se pudo registrar: '+(error.message||error.code||'error');
 }finally{if(button)button.disabled=false;}
}
async function submitBusinessRegistration(event){
 event.preventDefault();
 const payload={
  target_legal_name:ui.businessLegalName.value.trim(),
  target_trade_name:ui.businessTradeName.value.trim()||null,
  target_country_code:ui.businessCountry.value,
  target_tax_id_last4:ui.businessTaxLast4.value.trim().toUpperCase()||null,
  target_contact_name:ui.businessContactName.value.trim(),
  target_contact_phone:ui.businessPhone.value.trim()||null,
  target_website:ui.businessWebsite.value.trim()||null
 };
 if(!state.businessRegistrationAvailable){setMessage('El backend de altas no está disponible en este entorno.','error');return;}
 try{
  const pending=await getPendingRequestKey('request_business_registration',payload);
  await api('/rest/v1/rpc/request_business_registration',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({...payload,target_request_key:pending.key})});
  clearPendingRequestKey(pending.storageKey);
  ui.businessRegistrationForm.reset();
  setMessage('Solicitud enviada. Queda pendiente de revisión manual del CEO; no se ha concedido administración.','success');
  await loadOperations();
 }catch(error){
  setMessage('No se pudo enviar el alta empresarial: '+(error.message||error.code),'error');
 }
}

async function reviewBusinessRegistration(item,decision,reviewNote,button){
 if(!window.confirm(decision==='approve'?'¿Aprobar esta empresa? La aprobación solo creará participación básica, nunca administración.':'¿Rechazar esta solicitud?'))return;
 button.disabled=true;
 const payload={target_request:item.id,decision,review_note:reviewNote.trim()||null};
 try{
  const pending=await getPendingRequestKey('review_business_registration',payload);
  await api('/rest/v1/rpc/review_business_registration',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({...payload,target_request_key:pending.key})});
  clearPendingRequestKey(pending.storageKey);
  setMessage(decision==='approve'?'Empresa aprobada con permisos básicos. No se ha concedido administración.':'Solicitud rechazada y decisión registrada.','success');
  await loadOperations();
 }catch(error){
  button.disabled=false;
  setMessage('No se pudo revisar la solicitud: '+(error.message||error.code),'error');
 }
}


function setSoloMessage(text,type=''){ui.soloMessage.textContent=text;ui.soloMessage.className=`solo-first-message ${type}`;}
async function callGuestCollaboration(action,payload={}){
 if(!state.accessToken)throw new Error('AUTH_REQUIRED');
 if(state.expiresAt-Date.now()/1000<60)await refreshSession();
 const send=()=>fetch(`${SUPABASE_URL}/functions/v1/guest-collaboration`,{
  method:'POST',
  headers:{apikey:SUPABASE_PUBLISHABLE_KEY,Authorization:`Bearer ${state.accessToken}`,'Content-Type':'application/json'},
  body:JSON.stringify({action,...payload}),
  cache:'no-store',credentials:'omit',redirect:'error',referrerPolicy:'no-referrer'
 });
 let response=await send();
 if(response.status===401&&state.refreshToken){await refreshSession();response=await send();}
 let data={};try{data=await response.json();}catch{}
 if(!response.ok){const error=new Error(typeof data.error==='string'?data.error:'GUEST_COLLABORATION_REQUEST_FAILED');error.status=response.status;throw error;}
 return data;
}
async function loadSoloFirstWorkspace(){
 try{
  const [memberships,operations]=await Promise.all([
   api('/rest/v1/organization_members?select=organization_id,member_role,status,organizations!inner(name,status,is_synthetic)&status=eq.active&organizations.is_synthetic=eq.false&organizations.status=eq.active&order=created_at.desc'),
   api('/rest/v1/operations?select=id,reference,title,status,version,operation_type,owner_organization_id,created_by,created_at,updated_at,is_synthetic&is_synthetic=eq.false&order=updated_at.desc&limit=50')
  ]);
  const seen=new Set();
  state.soloFirstOrganizations=memberships.filter(item=>item.status==='active'&&!seen.has(item.organization_id)&&seen.add(item.organization_id));
  const ownedOrganizationIds=new Set(state.soloFirstOrganizations.map(item=>item.organization_id));
  state.realOperations=operations.filter(item=>item.is_synthetic===false);
  state.soloFirstOperations=operations.filter(item=>item.is_synthetic===false&&item.created_by===state.user?.id&&ownedOrganizationIds.has(item.owner_organization_id)&&item.status==='draft');
  renderAccessState();renderRealOperations();renderSoloFirstWorkspace();renderRealOperationCreate();
 }catch(error){
  state.soloFirstOrganizations=[];state.soloFirstOperations=[];state.realOperations=[];
  renderRealOperations();renderSoloFirstWorkspace();renderRealOperationCreate();
  setSoloMessage('No se pudo cargar el espacio solo-first. Comprueba los permisos de la empresa.', 'error');
 }
}
function renderRealOperationCreate(){
 const form=ui.realOperationCreateForm;
 if(!form)return;
 const organizations=state.soloFirstOrganizations;
 const owner=form.querySelector('[name="owner"]');
 if(owner){
  const previous=owner.value;
  owner.replaceChildren();
  const placeholder=document.createElement('option');placeholder.value='';placeholder.textContent='Selecciona tu empresa responsable';owner.append(placeholder);
  organizations.forEach(item=>{const option=document.createElement('option');option.value=item.organization_id;option.textContent=item.organizations?.name||item.organization_id;owner.append(option);});
  if(organizations.some(item=>item.organization_id===previous))owner.value=previous;
 }
 ['seller','carrier','buyer'].forEach(role=>{
  const select=form.querySelector(`[name="${role}"]`);
  if(!select)return;
  const previous=select.value;
  select.replaceChildren();
  const placeholder=document.createElement('option');placeholder.value='';placeholder.textContent='Busca y selecciona una empresa aprobada';select.append(placeholder);
  const results=state.partnerSearchResults[role]||[];
  results.forEach(item=>{const option=document.createElement('option');option.value=item.organization_id;option.textContent=item.organization_name;select.append(option);});
  select.disabled=results.length===0;
  if(results.some(item=>item.organization_id===previous))select.value=previous;
 });
 form.hidden=organizations.length===0;
 if(ui.realOperationCreateMessage){
  ui.realOperationCreateMessage.textContent=organizations.length===0
   ?'Necesitas pertenecer a una empresa real activa y aprobada para crear un expediente.'
   :'Selecciona tu empresa responsable y busca las otras empresas por nombre. Solo aparecen empresas aprobadas por FIA&CO.';
 }
}
async function searchPartnerOrganizations(role,button){
 const form=ui.realOperationCreateForm;
 if(!form||!['seller','carrier','buyer'].includes(role))return;
 const query=String(form.elements[role+'_query']?.value||'').trim();
 const owner=String(form.elements.owner?.value||'');
 const status=form.querySelector(`[data-partner-search-state="${role}"]`);
 if(query.length<3){if(status)status.textContent='Escribe al menos 3 caracteres.';return;}
 if(!owner){if(status)status.textContent='Selecciona primero tu empresa responsable.';return;}
 if(button)button.disabled=true;
 if(status)status.textContent='Buscando empresas aprobadas…';
 try{
  const result=await api('/rest/v1/rpc/search_operation_partner_organizations',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({target_owner_organization:owner,target_query:query,target_limit:10})});
  state.partnerSearchResults[role]=Array.isArray(result)?result:[];
  renderRealOperationCreate();
  if(status)status.textContent=state.partnerSearchResults[role].length
   ?`${state.partnerSearchResults[role].length} empresa(s) aprobada(s). Selecciona la correcta.`
   :'No hay empresas aprobadas que coincidan con esa búsqueda.';
 }catch(error){
  state.partnerSearchResults[role]=[];
  renderRealOperationCreate();
  if(status)status.textContent='No se pudo buscar: '+(error.message||error.code);
 }finally{if(button)button.disabled=false;}
}
async function submitRealOperationDraft(event){
 event.preventDefault();
 const form=event.currentTarget,data=new FormData(form);
 const title=String(data.get('title')||'').trim();
 const operationType=String(data.get('operation_type')||'');
 const owner=String(data.get('owner')||''),seller=String(data.get('seller')||'');
 const carrier=String(data.get('carrier')||''),buyer=String(data.get('buyer')||'');
 if(title.length<3||title.length>180){setSoloMessage('El título debe tener entre 3 y 180 caracteres.','error');return;}
 if(!state.soloFirstOrganizations.some(item=>item.organization_id===owner)){setSoloMessage('La empresa responsable debe ser una empresa activa a la que pertenezcas.','error');return;}
 if(!state.partnerSearchResults.seller.some(item=>item.organization_id===seller)
    ||!state.partnerSearchResults.carrier.some(item=>item.organization_id===carrier)
    ||!state.partnerSearchResults.buyer.some(item=>item.organization_id===buyer)){
  setSoloMessage('Busca y selecciona una empresa aprobada para cada papel.','error');return;
 }
 if(new Set([seller,carrier,buyer]).size!==3){setSoloMessage('Vendedor, transportista y comprador deben ser tres empresas distintas.','error');return;}
 if(![seller,carrier,buyer].includes(owner)){setSoloMessage('Tu empresa responsable debe ser una de las tres participantes.','error');return;}
 const payload={target_title:title,target_operation_type:operationType,target_owner_organization:owner,target_seller_organization:seller,target_carrier_organization:carrier,target_buyer_organization:buyer};
 const pending=await getPendingRequestKey('create_real_operation_draft',payload);
 setSoloMessage('Creando borrador empresarial real…');
 const button=form.querySelector('button[type="submit"]');
 if(button)button.disabled=true;
 try{
  const result=await api('/rest/v1/rpc/create_operation_draft',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({...payload,request_key:pending.key})});
  const operationId=typeof result==='string'?result:result?.id||result?.create_operation_draft;
  if(!operationId)throw new Error('DRAFT_CREATION_NO_OPERATION_ID');
  clearPendingRequestKey(pending.storageKey);
  form.reset();
  state.partnerSearchResults={seller:[],carrier:[],buyer:[]};
  await loadSoloFirstWorkspace();
  setSoloMessage('Borrador real creado. Las invitaciones todavía no están publicadas y no se han enviado correos. Publica el expediente cuando las tres empresas tengan L3 vigente.','success');
 }catch(error){
  setSoloMessage('No se pudo crear el borrador real: '+(error.message||error.code)+'. No se ha publicado ni enviado ninguna invitación.','error');
 }finally{if(button)button.disabled=false;}
}
function renderRealOperations(){
 if(!ui.realOperationList)return;
 ui.realOperationList.replaceChildren();
 if(!state.realOperations.length){ui.realOperationList.append(line('No hay operaciones empresariales visibles','Los expedientes aparecerán cuando tu empresa participe o cuando crees un borrador.'));return;}
 state.realOperations.forEach(operation=>{
  const row=document.createElement('li'),open=document.createElement('button');
  open.type='button';open.className='secondary';
  open.textContent=`${operation.reference} · ${operation.title} · ${operation.status}`;
  open.addEventListener('click',()=>loadDetail(operation));row.append(open);
  const ownerMember=state.soloFirstOrganizations.some(item=>item.organization_id===operation.owner_organization_id);
  if(operation.status==='draft'&&operation.created_by===state.user?.id&&ownerMember){
   const publish=document.createElement('button');publish.type='button';publish.textContent='Publicar invitaciones';publish.className='secondary';
   publish.addEventListener('click',()=>publishRealOperationDraft(operation,publish));row.append(publish);
  }
  ui.realOperationList.append(row);
 });
}
async function publishRealOperationDraft(operation,button){
 if(!operation||operation.is_synthetic!==false||operation.status!=='draft'||operation.created_by!==state.user?.id)return;
 if(!window.confirm('Se publicarán las invitaciones para las tres empresas. Cada empresa podrá verlas al entrar en FIA&CO. No se enviará ningún correo. La publicación exige autorización L3 vigente de las tres empresas. ¿Continuar?'))return;
 const payload={target_operation:operation.id,target_status:'invited',expected_version:Number(operation.version)};
 const pending=await getPendingRequestKey('publish_real_operation_draft',payload);
 if(button)button.disabled=true;
 setMessage('Comprobando L3 y publicando invitaciones…');
 try{
  await api('/rest/v1/rpc/transition_operation',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({...payload,request_key:pending.key})});
  clearPendingRequestKey(pending.storageKey);
  await loadOperations();
  setMessage('Invitaciones publicadas. Las empresas participantes ya pueden revisar y aceptar su papel al entrar en FIA&CO. No se ha enviado correo.','success');
 }catch(error){
  const reason=error.message||error.code||'ERROR';
  setMessage(reason.includes('TRUST_LEVEL_REQUIRED:L3_SHARED')
   ?'No se puede publicar todavía: las tres empresas deben tener L3 autorizado y vigente.'
   :'No se pudieron publicar las invitaciones: '+reason,'error');
 }finally{if(button)button.disabled=false;}
}
function renderSoloFirstWorkspace(){
 if(!ui.soloFirst)return;
 ui.soloOwnerOrg.replaceChildren();
 const placeholder=document.createElement('option');placeholder.value='';placeholder.textContent='Selecciona tu empresa activa';ui.soloOwnerOrg.append(placeholder);
 state.soloFirstOrganizations.forEach(item=>{const option=document.createElement('option');option.value=item.organization_id;option.textContent=item.organizations?.name||item.organization_id;ui.soloOwnerOrg.append(option);});
 ui.soloCreateForm.hidden=state.soloFirstOrganizations.length===0;
 if(!state.soloFirstOrganizations.length&&ui.soloMessage.textContent==='')setSoloMessage('No hay una empresa real activa disponible para iniciar una operación.');
 ui.soloOperationList.replaceChildren();
 if(!state.soloFirstOperations.length)ui.soloOperationList.append(line('Sin operaciones solo-first','Crea un borrador con una empresa activa para empezar.'));
 state.soloFirstOperations.forEach(operation=>{
  const row=document.createElement('div'),button=document.createElement('button');button.type='button';button.className='secondary';button.textContent=`${operation.reference} · ${operation.title} · ${operation.status}`;button.addEventListener('click',()=>selectSoloFirstOperation(operation));row.append(button);ui.soloOperationList.append(row);
 });
 if(state.selectedSoloOperation){
  const current=state.soloFirstOperations.find(item=>item.id===state.selectedSoloOperation.id);
  if(!current){state.selectedSoloOperation=null;ui.soloWorkspace.hidden=true;}else state.selectedSoloOperation=current;
 }else ui.soloWorkspace.hidden=true;
}
async function createSoloFirstDraft(event){
 event.preventDefault();
 const formElement=event.currentTarget;
 const form=new FormData(formElement);
 const payload={owner_organization_id:String(form.get('owner_organization_id')||''),owner_role:String(form.get('owner_role')||''),title:String(form.get('title')||'').trim(),operation_type:String(form.get('operation_type')||'standard')};
 if(!payload.owner_organization_id||payload.title.length<3){setSoloMessage('Selecciona una empresa y escribe un título válido.','error');return;}
 const pending=await getPendingRequestKey('create_solo_first_draft',payload);
 const button=ui.soloCreateForm.querySelector('button[type=submit]');button.disabled=true;setSoloMessage('Creando borrador solo-first…');
 try{
  const result=await callGuestCollaboration('create_solo_first_draft',{...payload,request_key:pending.key});
  clearPendingRequestKey(pending.storageKey);formElement.reset();await loadSoloFirstWorkspace();
  const created=state.soloFirstOperations.find(item=>item.id===result.operation_id);
  setSoloMessage('Borrador creado. Solo tu empresa participa hasta que invites a las demás.','success');
  if(created)await selectSoloFirstOperation(created);
 }catch(error){setSoloMessage(`No se pudo crear el borrador: ${error.message||'error de autorización'}.`,'error');}
 finally{button.disabled=false;}
}
async function selectSoloFirstOperation(operation){
 state.selectedSoloOperation=operation;ui.soloWorkspace.hidden=false;ui.soloInviteOutput.hidden=true;
 setSoloMessage(`Consultando colaboración de ${operation.reference}…`);
 try{
  const [invitations,events,evidence]=await Promise.all([
   callGuestCollaboration('list_guest_invitations',{operation_id:operation.id}),
   callGuestCollaboration('list_guest_events',{operation_id:operation.id}),
   callGuestCollaboration('list_guest_evidence',{operation_id:operation.id})
  ]);
  renderSoloFirstDetails(invitations.invitations||[],events.events||[],evidence.evidence||[]);
  setSoloMessage(`Expediente ${operation.reference} · colaboración sincronizada.`,'success');
 }catch(error){renderSoloFirstDetails([],[],[]);setSoloMessage(`No se pudo consultar la colaboración: ${error.message||'error de permisos'}.`,'error');}
}
function renderSoloFirstDetails(invitations,events,evidence){
 ui.soloInvitations.replaceChildren();
 if(!invitations.length)ui.soloInvitations.append(line('Sin invitaciones','Genera un enlace temporal para un papel pendiente.'));
 invitations.forEach(invitation=>{
  const row=document.createElement('div');
  row.append(line(`${({seller:'Vendedor',carrier:'Transportista',buyer:'Comprador'})[invitation.participant_role]||invitation.participant_role} · ${invitation.status}`,`Caduca: ${new Date(invitation.expires_at).toLocaleString('es-ES')}`));
  if(['pending','consumed'].includes(invitation.status)){
   const button=document.createElement('button');button.type='button';button.className='danger';button.textContent='Revocar acceso';button.addEventListener('click',()=>revokeSoloFirstInvitation(invitation.id));row.append(button);
  }
  ui.soloInvitations.append(row);
 });
 ui.soloEvents.replaceChildren();
 if(!events.length)ui.soloEvents.append(line('Sin actividad de invitados'));
 events.forEach(item=>{
  const detail=item.event_data?.description||item.event_data?.note||'';
  ui.soloEvents.append(line(`${item.event_type} · ${item.participant_role}`,`${new Date(item.created_at).toLocaleString('es-ES')}${detail?` · ${detail}`:''}`));
 });
 ui.soloEvidence.replaceChildren();
 if(!evidence.length)ui.soloEvidence.append(line('Sin fotos ni documentos'));
 evidence.forEach(item=>{
  const row=document.createElement('div');
  row.append(line(`${item.participant_role} · ${item.mime_type}`,`${item.byte_size} bytes · ${item.scan_status} · ${item.metadata_status}`));
  if(item.scan_status==='clean'&&item.metadata_status==='stripped'&&item.download_url){
   try{
    const url=new URL(item.download_url);
    if(url.origin===new URL(SUPABASE_URL).origin){
     const link=document.createElement('a');link.href=url.toString();link.target='_blank';link.rel='noopener noreferrer';link.textContent='Descargar evidencia verificada';row.append(link);
    }
   }catch{}
  }
  ui.soloEvidence.append(row);
 });
}
async function createSoloFirstInvitation(event){
 event.preventDefault();if(!state.selectedSoloOperation)return;
 const role=String(new FormData(event.currentTarget).get('role')||'');
 const button=ui.soloInviteForm.querySelector('button[type=submit]');button.disabled=true;setSoloMessage('Generando invitación temporal…');
 try{
  const result=await callGuestCollaboration('create_invitation',{operation_id:state.selectedSoloOperation.id,role});
  ui.soloInviteUrl.value=result.invitation_url;ui.soloInvitePin.value=result.pin;ui.soloInviteOutput.hidden=false;
  setSoloMessage('Invitación creada. Copia el enlace y comparte el PIN por un canal separado. No se ha enviado nada automáticamente.','success');
  await selectSoloFirstOperation(state.selectedSoloOperation);ui.soloInviteOutput.hidden=false;setSoloMessage('Invitación creada. Copia el enlace y comparte el PIN por un canal separado. No se ha enviado nada automáticamente.','success');
 }catch(error){setSoloMessage(`No se pudo generar la invitación: ${error.message||'error de permisos'}.`,'error');}
 finally{button.disabled=false;}
}
async function revokeSoloFirstInvitation(invitationId){
 if(!window.confirm('Se revocará la invitación o sesión de invitado. ¿Continuar?'))return;
 try{await callGuestCollaboration('revoke_invitation',{invitation_id:invitationId});setSoloMessage('Acceso revocado.','success');await selectSoloFirstOperation(state.selectedSoloOperation);}
 catch(error){setSoloMessage(`No se pudo revocar el acceso: ${error.message||'error'}.`,'error');}
}
async function copySoloFirstField(input){
 const value=input.value;if(!value)return;
 try{
  if(navigator.clipboard&&window.isSecureContext)await navigator.clipboard.writeText(value);
  else{input.focus();input.select();if(!document.execCommand('copy'))throw new Error('COPY_UNAVAILABLE');}
  setSoloMessage('Copiado. Recuerda compartir el PIN por separado.','success');
 }catch{input.focus();input.select();setSoloMessage('Selecciona el contenido y cópialo manualmente.');}
}

async function loadDetail(operation){
 state.selected=operation;setMessage(`Abriendo ${operation.reference}…`);
 try{
  const encoded=encodeURIComponent(operation.id);
  const [participants,quotes,incidents,audit,recoveries,memberships,confirmations]=await Promise.all([
   api(`/rest/v1/operation_participants?select=id,organization_id,participant_role,status,accepted_by,responsibility,organizations(name,is_synthetic)&operation_id=eq.${encoded}&order=participant_role`),
   api(`/rest/v1/logistics_quotes?select=id,label,amount_cents,eta_days,status,provider_organization_id,organizations(name,demo_code)&operation_id=eq.${encoded}&order=amount_cents`),
   api(`/rest/v1/operation_incidents?select=id,incident_type,description,status,blocks_progress,created_at,resolved_at&operation_id=eq.${encoded}&order=created_at.desc`),
   api(`/rest/v1/operation_audit_timeline?select=id,event_type,created_at&operation_id=eq.${encoded}&order=id.desc&limit=40`),
   api(`/rest/v1/operations?select=id,reference,title,status&parent_operation_id=eq.${encoded}&order=created_at.desc`),
   api('/rest/v1/organization_members?select=organization_id,status,member_role&status=eq.active'),
   api(`/rest/v1/operation_confirmations?select=id,participant_role,confirmation_type,confirmed_by,confirmed_at&operation_id=eq.${encoded}&order=confirmed_at.asc`)
  ]);
  const [costResult,financeResult]=await Promise.allSettled([
   api(`/rest/v1/operation_cost_items?select=id,category,label,amount_cents&operation_id=eq.${encoded}&order=created_at`),
   api(`/rest/v1/operation_financials?select=amount_cents,total_cost_cents,margin_floor_cents,calculated_margin_cents,margin_status,updated_at&operation_id=eq.${encoded}`)
  ]);
  const optionalFinance=result=>{
   if(result.status==='fulfilled')return result.value;
   if([401,403].includes(result.reason?.status))return [];
   throw result.reason;
  };
  const costs=optionalFinance(costResult),financials=optionalFinance(financeResult);
  state.memberships=memberships;state.detail={participants,quotes,costs,incidents,audit,recoveries,financials,confirmations};
  renderDetail();setMessage('Expediente sincronizado.','success');
 }catch(error){if(error.status===401)clearSession();setMessage(`No se pudo abrir el expediente (${error.code||error.message}).`,'error');}
}
function fill(container,items,empty,renderer){container.replaceChildren();if(!items.length){container.append(line(empty));return;}items.forEach(item=>container.append(renderer(item)));}
function renderDetail(){const op=state.selected,d=state.detail;if(!op||!d)return;const finance=d.financials[0];ui.detail.hidden=false;$('[data-operation-title]').textContent=`${op.reference} · ${op.title}`;$('[data-operation-status]').textContent=op.status;$('[data-total]').textContent=finance?money(finance.amount_cents):'Solo visible para la empresa titular';$('[data-costs]').textContent=finance?money(finance.total_cost_cents):'Solo visible para la empresa titular';$('[data-margin]').textContent=finance?`${money(finance.calculated_margin_cents)} · ${finance.margin_status}`:'Solo visible para la empresa titular';
fill($('[data-participants]'),d.participants,'Sin participantes',item=>line(`${({seller:'Vendedor',carrier:'Transportista',buyer:'Comprador'})[item.participant_role]} · ${item.organizations?.name||'Organización'}`,`${item.responsibility} · ${item.status}`));
fill($('[data-quotes]'),d.quotes,'Sin presupuestos logísticos',item=>{const wrap=document.createElement('div');wrap.append(line(item.organizations?.name||item.label,`${money(item.amount_cents)} · ${item.eta_days??'—'} días · ${item.status}`));if(item.status!=='selected'){const button=document.createElement('button');button.type='button';button.className='secondary';button.textContent='Seleccionar';button.addEventListener('click',()=>selectQuote(item.id));wrap.append(button);}return wrap;});
fill($('[data-cost-items]'),d.costs,finance?'Sin partidas de coste':'Información interna solo visible para la empresa titular',item=>line(item.label,`${item.category} · ${money(item.amount_cents)}`));
const incidents=[...d.incidents,...d.recoveries.map(item=>({description:`Suboperación ${item.reference}: ${item.title}`,status:item.status,incident_type:'recovery'}))];fill($('[data-incidents]'),incidents,'Sin incidencias abiertas',item=>line(item.description,`${item.incident_type} · ${item.status}`));
 const activeOrganizationIds=new Set(state.memberships.filter(item=>item.status==='active').map(item=>item.organization_id));const acceptedRealParticipant=d.participants.some(item=>activeOrganizationIds.has(item.organization_id)&&item.status==='accepted'&&item.accepted_by===state.user?.id);
 const realIncidentActions=$('[data-real-incident-actions]',ui.detail);realIncidentActions.replaceChildren();
 if(op.is_synthetic===false&&acceptedRealParticipant&&op.created_by===state.user?.id&&['draft','invited','accepted','blocked'].includes(op.status)){
  d.incidents.filter(item=>item.status==='open').forEach(item=>{const button=document.createElement('button');button.type='button';button.className='secondary';button.textContent='Resolver incidencia';button.addEventListener('click',()=>resolveRealIncident(item));realIncidentActions.append(button);});
 }
fill($('[data-audit]'),d.audit,'Sin eventos',item=>{const row=line(item.event_type,new Date(item.created_at).toLocaleString('es-ES'));row.className='audit-row';return row;});
const blocked=op.status==='blocked';$$('[data-recovery]',ui.detail).forEach(button=>button.disabled=!blocked);$('[data-resolve-incident]').disabled=!d.incidents.some(item=>item.status==='open');$('[data-synthetic-scenario]',ui.detail).hidden=op.is_synthetic!==true;$('[data-real-incident-form]',ui.detail).hidden=op.is_synthetic===true||['completed','cancelled'].includes(op.status)||!acceptedRealParticipant;renderQuoteSubmission();renderConfirmationActions();}

function eligibleCarrier(){const activeOrgIds=new Set(state.memberships.filter(item=>item.status==='active').map(item=>item.organization_id));return state.detail?.participants.find(item=>item.participant_role==='carrier'&&item.status==='accepted'&&item.accepted_by===state.user?.id&&activeOrgIds.has(item.organization_id))||null;}
function renderQuoteSubmission(){const form=$('[data-quote-submit]');if(!form)return;const carrier=eligibleCarrier(),allowed=Boolean(carrier&&['invited','accepted'].includes(state.selected?.status));form.hidden=!allowed;if(allowed)$('[data-quote-provider]').textContent=carrier.organizations?.name||'Transportista autorizado';}

function renderConfirmationActions(){
 const host=$('[data-confirmation-actions]');host.replaceChildren();
 const activeOrganizations=new Set(state.memberships.filter(item=>item.status==='active').map(item=>item.organization_id));
 const participant=state.detail.participants.find(item=>activeOrganizations.has(item.organization_id)&&item.status==='accepted'&&item.accepted_by===state.user?.id);
 if(!participant){host.append(line('Sin acciones disponibles','La cuenta debe haber aceptado su propio papel en una empresa activa.'));return;}
 const role=participant.participant_role;
 const recorded=new Set(state.detail.confirmations.filter(item=>item.participant_role===role).map(item=>item.confirmation_type));
 const add=(type,label)=>{
  if(recorded.has(type))return;
  const button=document.createElement('button');button.type='button';button.textContent=label;
  button.addEventListener('click',()=>confirmAction(role,type));host.append(button);
 };
 const status=state.selected?.status;
 if(role==='seller'&&status==='accepted'){
  if(!recorded.has('terms'))add('terms','Confirmar condiciones');
  else add('dispatch','Confirmar expedición');
 }else if(role==='carrier'&&status==='accepted'){
  add('pickup','Confirmar recogida');
 }else if(role==='carrier'&&status==='in_transit'){
  add('delivery','Confirmar entrega');
 }else if(role==='buyer'&&['delivered','completed'].includes(status)){
  add('receipt','Confirmar recepción');
  add('completion','Confirmar cierre');
 }
 if(!host.children.length)host.append(line('Sin acciones pendientes','Las confirmaciones disponibles dependen del estado del expediente.'));
}
async function acceptParticipation(role){const payload={target_operation:state.selected.id,target_role:role},pending=await getPendingRequestKey('accept_operation_invitation',payload);await mutate('/rest/v1/rpc/accept_operation_invitation',{...payload,request_key:pending.key},'Participación aceptada.',false,'POST',pending.storageKey);}
async function selectQuote(id){const payload={target_quote:id},pending=await getPendingRequestKey('select_logistics_quote',payload);await mutate('/rest/v1/rpc/select_logistics_quote',{...payload,request_key:pending.key},'Presupuesto logístico seleccionado.',false,'POST',pending.storageKey);}
async function submitLogisticsQuote(event){
 event.preventDefault();
 const form=event.currentTarget,carrier=eligibleCarrier();
 if(!carrier||!state.selected||!['invited','accepted'].includes(state.selected.status)){
  setMessage('Solo la cuenta transportista que aceptó la participación puede enviar ofertas.','error');return;
 }
 const label=form.elements.label.value.trim(),amount=Number(form.elements.amount.value),amountCents=Math.round(amount*100),etaRaw=form.elements.eta.value.trim(),etaDays=etaRaw===''?null:Number(etaRaw);
 if(label.length<2||label.length>160||!Number.isFinite(amount)||amount<=0||!Number.isSafeInteger(amountCents)||Math.abs(amount*100-amountCents)>1e-7){
  setMessage('Revisa la descripción y el importe: debe ser mayor que cero y tener como máximo dos decimales.','error');return;
 }
 if(etaDays!==null&&(!Number.isInteger(etaDays)||etaDays<0||etaDays>365)){
  setMessage('El plazo debe ser un número entero entre 0 y 365 días.','error');return;
 }
 const payload={operation_id:state.selected.id,provider_organization_id:carrier.organization_id,label,amount_cents:amountCents,currency:'EUR',eta_days:etaDays,status:'offered',created_by:state.user.id};
 const pending=await getPendingRequestKey('logistics_quote_submission',payload),row={id:pending.key,...payload};
 setMessage('Enviando oferta logística…');
 try{
  const rows=await api('/rest/v1/logistics_quotes?on_conflict=id',{method:'POST',headers:{'Content-Type':'application/json',Prefer:'resolution=ignore-duplicates,return=representation'},body:JSON.stringify(row)});
  if(!Array.isArray(rows)||rows.length===0){
   const existing=await api('/rest/v1/logistics_quotes?select=id,operation_id,provider_organization_id,label,amount_cents,currency,eta_days,status,created_by&id=eq.'+encodeURIComponent(pending.key));
   const prior=existing[0],priorEta=prior?.eta_days==null?null:Number(prior.eta_days);
   if(!prior||prior.operation_id!==payload.operation_id||prior.provider_organization_id!==payload.provider_organization_id||prior.label!==payload.label||Number(prior.amount_cents)!==payload.amount_cents||prior.currency!==payload.currency||priorEta!==payload.eta_days||prior.status!=='offered'||prior.created_by!==payload.created_by)throw new Error('IDEMPOTENCY_KEY_REUSED');
  }
  clearPendingRequestKey(pending.storageKey);form.reset();
  setMessage('Oferta enviada. Queda pendiente de selección por la empresa responsable.','success');
  await loadOperations();
 }catch(error){setMessage('No se pudo enviar la oferta: '+(error.message||error.code)+'.','error');}
}
async function confirmAction(role,type){
 const payload={operation_id:state.selected.id,participant_role:role,confirmation_type:type,confirmed_by:state.user.id,metadata:{synthetic:state.selected?.is_synthetic===true}},pending=await getPendingRequestKey('operation_confirmation',payload);
 setMessage('Procesando…');
 try{
  const rows=await api('/rest/v1/operation_confirmations?on_conflict=operation_id,idempotency_key',{method:'POST',headers:{'Content-Type':'application/json',Prefer:'resolution=ignore-duplicates,return=representation'},body:JSON.stringify({...payload,idempotency_key:pending.key})});
  if(!Array.isArray(rows)||rows.length===0){
   const existing=await api(`/rest/v1/operation_confirmations?select=operation_id,participant_role,confirmation_type,confirmed_by,idempotency_key&operation_id=eq.${encodeURIComponent(payload.operation_id)}&idempotency_key=eq.${encodeURIComponent(pending.key)}`);
   const prior=existing[0];
   if(!prior||prior.operation_id!==payload.operation_id||prior.participant_role!==role||prior.confirmation_type!==type||prior.confirmed_by!==state.user.id)throw new Error('IDEMPOTENCY_KEY_REUSED');
  }
  clearPendingRequestKey(pending.storageKey);
  setMessage('Confirmación registrada; el estado se recalculó automáticamente.','success');
  await refreshRealOperation(state.selected.id);
 }catch(error){setMessage(`Acción bloqueada: ${error.message||error.code}.`,'error');}
}
async function submitRealIncident(event){
 event.preventDefault();
 if(!state.selected||state.selected.is_synthetic!==false){setMessage('La incidencia empresarial requiere un expediente real.','error');return;}
 const form=event.currentTarget,data=new FormData(form);
 const payload={operation_id:state.selected.id,incident_type:String(data.get('incident_type')||''),description:String(data.get('description')||'').trim(),blocks_progress:data.get('blocks_progress')==='on',opened_by:state.user.id};
 if(!['data_error','logistics','documentation','security','other'].includes(payload.incident_type)||payload.description.length<3||payload.description.length>1000){setMessage('Revisa el tipo y la descripción de la incidencia (3–1000 caracteres).','error');return;}
 const pending=await getPendingRequestKey('real_operation_incident',payload),row={id:pending.key,...payload};
 setMessage('Registrando incidencia empresarial…');
 try{
  const rows=await api('/rest/v1/operation_incidents?on_conflict=id',{method:'POST',headers:{'Content-Type':'application/json',Prefer:'resolution=ignore-duplicates,return=representation'},body:JSON.stringify(row)});
  if(!Array.isArray(rows)||rows.length===0){
   const existing=await api(`/rest/v1/operation_incidents?select=id,operation_id,incident_type,description,blocks_progress,opened_by,status&id=eq.${encodeURIComponent(pending.key)}`);
   const prior=existing[0];
   if(!prior||prior.operation_id!==payload.operation_id||prior.incident_type!==payload.incident_type||prior.description!==payload.description||prior.blocks_progress!==payload.blocks_progress||prior.opened_by!==state.user.id||prior.status!=='open')throw new Error('IDEMPOTENCY_KEY_REUSED');
  }
  clearPendingRequestKey(pending.storageKey);form.reset();setMessage('Incidencia registrada. El expediente se actualizará según su gravedad.','success');await refreshRealOperation(state.selected.id);
 }catch(error){setMessage(`No se pudo registrar la incidencia: ${error.message||error.code}.`,'error');}
}
async function resolveRealIncident(incident){
 if(!state.selected||state.selected.is_synthetic!==false||state.selected.created_by!==state.user?.id)return;
 const note=window.prompt('Describe la resolución (3–1000 caracteres):','');
 if(note===null)return;
 const resolution=note.trim();if(resolution.length<3||resolution.length>1000){setMessage('La nota de resolución debe tener entre 3 y 1000 caracteres.','error');return;}
 const payload={status:'resolved',resolved_by:state.user.id,resolution_note:resolution};
 try{
  const rows=await api(`/rest/v1/operation_incidents?id=eq.${encodeURIComponent(incident.id)}`,{method:'PATCH',headers:{'Content-Type':'application/json',Prefer:'return=representation'},body:JSON.stringify(payload)});
  if(!Array.isArray(rows)||rows.length===0){
   const current=await api(`/rest/v1/operation_incidents?select=id,status,resolved_by,resolution_note&id=eq.${encodeURIComponent(incident.id)}`);
   const prior=current[0];if(!prior||prior.status!=='resolved'||prior.resolved_by!==state.user.id||prior.resolution_note!==resolution)throw new Error('INCIDENT_RESOLUTION_NOT_CONFIRMED');
  }
  setMessage('Resolución registrada y auditada.','success');await refreshRealOperation(state.selected.id);
 }catch(error){setMessage(`No se pudo resolver la incidencia: ${error.message||error.code}.`,'error');}
}
async function openIncident(){if(state.detail?.incidents.some(item=>item.status==='open'))return;await mutate('/rest/v1/operation_incidents',{operation_id:state.selected.id,incident_type:'logistics',description:'Fallo sintético de una pieza detectado antes de finalizar el tractor',status:'open',blocks_progress:true,opened_by:state.user.id},'Pieza fallida: expediente bloqueado y recuperación disponible.',true);}
async function createRecovery(value){const [sender,carrier]=value.split('|'),payload={target_parent:state.selected.id,sender_demo_code:sender,carrier_demo_code:carrier,part_description:'Pieza de sustitución sintética'},pending=await getPendingRequestKey('create_synthetic_part_recovery',payload);await mutate('/rest/v1/rpc/create_synthetic_part_recovery',{...payload,request_key:pending.key},'Suboperación de pieza creada y vinculada.',false,'POST',pending.storageKey);}
async function resolveIncident(){const incident=state.detail.incidents.find(item=>item.status==='open');if(!incident)return;await mutate(`/rest/v1/operation_incidents?id=eq.${encodeURIComponent(incident.id)}`,{status:'resolved',resolved_by:state.user.id,resolved_at:new Date().toISOString(),resolution_note:'Pieza sintética entregada y recuperación revisada'},'Incidencia resuelta; el expediente vuelve al último estado válido.',true,'PATCH');}
async function mutate(path,body,success,preferReturn=false,method='POST',pendingStorageKey=null){setMessage('Procesando…');try{await api(path,{method,headers:{'Content-Type':'application/json',Prefer:preferReturn?'return=representation':'return=minimal'},body:JSON.stringify(body)});if(pendingStorageKey)clearPendingRequestKey(pendingStorageKey);setMessage(success,'success');await loadOperations();}catch(error){setMessage(`Acción bloqueada: ${error.message||error.code}.`,'error');}}

function savePendingAccess(displayName,demoCode){sessionStorage.setItem('fia_pending_pilot_access',JSON.stringify({displayName,demoCode}));}
function readPendingAccess(){try{return JSON.parse(sessionStorage.getItem('fia_pending_pilot_access')||'null');}catch{return null;}}
async function requestPilotAccess(displayName,demoCode){
 if(!PILOT_DEMO_CODES.has(demoCode))throw new Error('PILOT_ORGANIZATION_NOT_ALLOWED');
 await api('/rest/v1/rpc/request_pilot_access',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({target_demo_code:demoCode,target_display_name:displayName})});
}
async function signUp(event){event.preventDefault();const displayName=ui.registerName.value.trim(),email=ui.registerEmail.value.trim(),password=ui.registerPassword.value;if(!displayName||!email||password.length<16)return setMessage('Completa el nombre, correo y una contraseña única de al menos 16 caracteres.','error');setMessage('Creando cuenta…');try{const payload=await supabase.signUp(email,password,{display_name:displayName});ui.registerPassword.value='';if(payload?.access_token){saveSession(payload);render();await loadOperations();setMessage('Cuenta creada. Ya puedes registrar tu empresa para revisión manual del CEO.','success');}else setMessage('Cuenta creada. Verifica tu correo y después inicia sesión para registrar tu empresa.','success');}catch(error){ui.registerPassword.value='';setMessage(`No se pudo crear la cuenta: ${error.message||error.code}.`,'error');}}
async function submitAccessRequest(event){
 event.preventDefault();
 const displayName=ui.accessName.value.trim(),demoCode=ui.accessCompany.value;
 if(!displayName)return setMessage('Indica un nombre visible.','error');
 if(!PILOT_DEMO_CODES.has(demoCode))return setMessage('Selecciona una de las tres empresas autorizadas para el piloto.','error');
 setMessage('Enviando solicitud…');
 try{
  await requestPilotAccess(displayName,demoCode);
  await loadOperations();
  setMessage('Solicitud registrada. El acceso seguirá bloqueado hasta la aprobación y activación de una concesión temporal.','success');
 }catch{
  setMessage('No se pudo registrar la solicitud. Comprueba tu sesión o inténtalo más tarde.','error');
 }
}
async function signIn(event){event.preventDefault();const email=ui.email.value.trim(),password=ui.password.value;if(!email||!password)return setMessage('Introduce tu correo y contraseña.','error');setMessage('Verificando acceso…');try{const payload=await supabase.signInWithPassword(email,password);ui.password.value='';saveSession(payload);render();await loadOperations();}catch(error){ui.password.value='';clearSession();setMessage(`Acceso denegado: ${error.message||error.code}.`,'error');}}

const inventory={items:[],reservations:[]};
const inventoryHost=$('[data-inventory]');
const inventoryMessage=(message,type='')=>{ui.message.textContent=message;ui.message.className=type;};
const inventoryManagers=()=>state.memberships.filter(m=>m.status==='active'&&['manager','admin','ceo'].includes(m.member_role));
function inventorySelect(node,items,label,value){node.replaceChildren();items.forEach(item=>{const option=document.createElement('option');option.value=item[value];option.textContent=label(item);node.append(option);});}
async function loadInventory(){if(!inventoryHost)return false;const managers=inventoryManagers();inventoryHost.hidden=!managers.length;if(!managers.length){inventory.items=[];inventory.reservations=[];for(const selector of ['[data-inventory-org]','[data-inventory-item]','[data-reservation-item]','[data-reservation-operation]'])inventorySelect($(selector),[],()=>'', 'id');$('[data-inventory-stock]').replaceChildren();$('[data-inventory-reservations]').replaceChildren();return true;}try{const [stock,reservations]=await Promise.all([api('/rest/v1/inventory_stock?select=item_id,organization_id,sku,description,unit,active,on_hand,reserved,available&order=sku'),api('/rest/v1/inventory_reservations?select=id,item_id,organization_id,operation_id,quantity,status,created_at&status=eq.reserved&order=created_at.desc')]);const orgs=new Set(managers.map(m=>m.organization_id));inventory.items=stock.filter(i=>orgs.has(i.organization_id));inventory.reservations=reservations.filter(r=>orgs.has(r.organization_id));inventorySelect($('[data-inventory-org]'),managers,m=>m.organization_id,'organization_id');inventorySelect($('[data-inventory-item]'),inventory.items,i=>i.sku+' · '+i.description,'item_id');inventorySelect($('[data-reservation-item]'),inventory.items.filter(i=>i.active&&Number(i.available)>0),i=>i.sku+' · disponible '+i.available+' '+i.unit,'item_id');inventorySelect($('[data-reservation-operation]'),state.operations,o=>o.reference+' · '+o.title,'id');const stockHost=$('[data-inventory-stock]');stockHost.replaceChildren();if(!inventory.items.length)stockHost.append(line('Todavía no hay artículos','Crea el primero para empezar.'));inventory.items.forEach(i=>stockHost.append(line(i.sku+' · '+i.description,'Existencias: '+i.on_hand+' '+i.unit+' · Reservadas: '+i.reserved+' · Disponibles: '+i.available)));const host=$('[data-inventory-reservations]');host.replaceChildren();if(!inventory.reservations.length)host.append(line('Sin reservas activas'));inventory.reservations.forEach(r=>{const item=inventory.items.find(i=>i.item_id===r.item_id),operation=state.operations.find(o=>o.id===r.operation_id),row=document.createElement('div');row.append(line((item?.sku||'Artículo')+' · '+r.quantity,operation?operation.reference+' · '+operation.title:'Operación '+r.operation_id));[['fulfilled','Confirmar salida y cumplir'],['released','Liberar reserva']].forEach(pair=>{const button=document.createElement('button');button.type='button';button.className='secondary';button.textContent=pair[1];button.addEventListener('click',()=>closeInventoryReservation(r.id,pair[0]));row.append(button);});host.append(row);});return true;}catch(error){inventory.items=[];inventory.reservations=[];inventorySelect($('[data-inventory-item]'),[],()=>'', 'id');inventorySelect($('[data-reservation-item]'),[],()=>'', 'id');$('[data-inventory-stock]').replaceChildren(line('Inventario no disponible','Comprueba la conexión y vuelve a actualizar.'));$('[data-inventory-reservations]').replaceChildren();inventoryMessage('Inventario no disponible: '+(error.message||error.code),'error');return false;}}
async function createInventoryItem(event){event.preventDefault();const data=new FormData(event.currentTarget);try{await api('/rest/v1/inventory_items',{method:'POST',headers:{'Content-Type':'application/json',Prefer:'return=minimal'},body:JSON.stringify({organization_id:data.get('organization'),sku:String(data.get('sku')).trim(),description:String(data.get('description')).trim(),unit:String(data.get('unit')).trim(),created_by:state.user.id})});event.currentTarget.reset();inventoryMessage('Artículo creado.','success');await loadInventory();}catch(error){inventoryMessage('No se pudo crear el artículo: '+(error.message||error.code),'error');}}
async function recordInventoryMovement(event){event.preventDefault();const data=new FormData(event.currentTarget),payload={target_item:data.get('item'),movement:data.get('movement'),amount:Number(data.get('quantity')),explanation:String(data.get('note')).trim(),linked_operation:null};try{const pending=await getPendingRequestKey('record_inventory_movement',payload);await api('/rest/v1/rpc/record_inventory_movement',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({...payload,p_request_key:pending.key})});clearPendingRequestKey(pending.storageKey);event.currentTarget.reset();inventoryMessage('Movimiento registrado.','success');await loadInventory();}catch(error){inventoryMessage('Movimiento rechazado: '+(error.message||error.code),'error');}}
async function reserveInventory(event){event.preventDefault();const data=new FormData(event.currentTarget),payload={target_item:data.get('item'),target_operation:data.get('operation'),amount:Number(data.get('quantity'))};try{const pending=await getPendingRequestKey('reserve_inventory_item',payload);await api('/rest/v1/rpc/reserve_inventory_item',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({...payload,p_request_key:pending.key})});clearPendingRequestKey(pending.storageKey);event.currentTarget.reset();inventoryMessage('Reserva creada. El stock físico no se ha descontado.','success');await loadInventory();}catch(error){inventoryMessage('No se pudo reservar: '+(error.message||error.code),'error');}}
async function closeInventoryReservation(id,status){const question=status==='fulfilled'?'Se registrará una salida real del stock. ¿Confirmas el cumplimiento?':'¿Liberar esta reserva?';if(!window.confirm(question))return;try{await api('/rest/v1/rpc/release_inventory_reservation',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({target_reservation:id,final_status:status})});inventoryMessage(status==='fulfilled'?'Reserva cumplida y salida descontada.':'Reserva liberada.','success');await loadInventory();}catch(error){inventoryMessage('No se pudo cerrar la reserva: '+(error.message||error.code),'error');}}
$('[data-real-incident-form]')?.addEventListener('submit',submitRealIncident);
 ui.realOperationCreateForm?.addEventListener('submit',submitRealOperationDraft);
 $$('[data-search-partner]').forEach(button=>button.addEventListener('click',()=>searchPartnerOrganizations(button.dataset.searchPartner,button)));
 ui.realOperationCreateForm?.querySelector('[name="owner"]')?.addEventListener('change',()=>{
  state.partnerSearchResults={seller:[],carrier:[],buyer:[]};
  renderRealOperationCreate();
 });
 ui.ceoAuthorityForm?.addEventListener('submit',submitCeoAuthorityDecision);
 ui.platformTeamForm?.addEventListener('submit',submitPlatformTeamDecision);
 ui.ceoAuthorityOrganization?.addEventListener('change',renderCeoAuthorityCandidates);
$('[data-inventory-item-form]')?.addEventListener('submit',createInventoryItem);
$('[data-inventory-movement-form]')?.addEventListener('submit',recordInventoryMovement);
$('[data-inventory-reservation-form]')?.addEventListener('submit',reserveInventory);
$('[data-quote-submit]')?.addEventListener('submit',submitLogisticsQuote);ui.createForm?.addEventListener('submit',submitOperationDraft);ui.soloCreateForm?.addEventListener('submit',createSoloFirstDraft);ui.soloInviteForm?.addEventListener('submit',createSoloFirstInvitation);$('[data-copy-invite-url]')?.addEventListener('click',()=>copySoloFirstField(ui.soloInviteUrl));$('[data-copy-invite-pin]')?.addEventListener('click',()=>copySoloFirstField(ui.soloInvitePin));ui.businessRegistrationForm?.addEventListener('submit',submitBusinessRegistration);ui.form.addEventListener('submit',signIn);ui.registerForm.addEventListener('submit',signUp);ui.accessRequestForm?.addEventListener('submit',submitAccessRequest);ui.refresh.addEventListener('click',loadOperations);ui.logout.addEventListener('click',logout);
$('[data-open-incident]').addEventListener('click',openIncident);$('[data-resolve-incident]').addEventListener('click',resolveIncident);$$('[data-recovery]').forEach(button=>button.addEventListener('click',()=>createRecovery(button.dataset.recovery)));window.addEventListener('pagehide',clearSession);render();
