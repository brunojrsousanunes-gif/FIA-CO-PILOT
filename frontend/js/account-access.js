import { SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY } from './supabase-public-config.js';

const $=(selector,root=document)=>root.querySelector(selector);
const registerForm=$('[data-register-form]');
const loginForm=$('[data-login-form]');
const registerMessage=$('[data-register-message]');
const loginMessage=$('[data-login-message]');

function showMessage(node,message,type=''){
  node.textContent=message;
  node.className='message'+(type?' '+type:'');
}
function friendlyError(error){
  const message=String(error?.message||'').toLowerCase();
  if(message.includes('invalid login credentials'))return 'El correo o la contraseña no son correctos.';
  if(message.includes('email not confirmed'))return 'Primero debes confirmar tu correo desde el mensaje que te envió FIA&CO.';
  if(message.includes('user already registered'))return 'Ese correo ya tiene una cuenta. Prueba a iniciar sesión.';
  if(message.includes('password should be')||message.includes('password is'))return 'La contraseña no cumple los requisitos. Usa al menos 16 caracteres.';
  if(message.includes('rate limit')||message.includes('too many requests'))return 'Se han realizado demasiados intentos. Espera un poco y vuelve a probar.';
  if(message.includes('fetch')||message.includes('network'))return 'No hay conexión con el servicio de acceso. Comprueba internet e inténtalo de nuevo.';
  return 'No se ha podido completar la operación. Comprueba los datos e inténtalo de nuevo.';
}
async function authRequest(path,payload){
  const response=await fetch(SUPABASE_URL+path,{
    method:'POST',
    headers:{apikey:SUPABASE_PUBLISHABLE_KEY,'Content-Type':'application/json'},
    body:JSON.stringify(payload),
    cache:'no-store',
    credentials:'omit',
    referrerPolicy:'no-referrer'
  });
  const result=await response.json().catch(()=>({}));
  if(!response.ok){
    const error=new Error(result.msg||result.message||result.error_description||result.error||'AUTH_REQUEST_FAILED');
    error.status=response.status;
    throw error;
  }
  return result;
}

registerForm.addEventListener('submit',async event=>{
  event.preventDefault();
  const data=new FormData(registerForm);
  const name=String(data.get('name')||'').trim();
  const email=String(data.get('email')||'').trim().toLowerCase();
  const password=String(data.get('password')||'');
  const confirmation=String(data.get('password-confirm')||'');
  if(name.length<2||!email||password.length<16){
    showMessage(registerMessage,'Completa el nombre y el correo. La contraseña debe tener al menos 16 caracteres.','error');
    return;
  }
  if(password!==confirmation){
    showMessage(registerMessage,'Las dos contraseñas no coinciden.','error');
    return;
  }
  const button=registerForm.querySelector('button[type="submit"]');
  button.disabled=true;
  showMessage(registerMessage,'Creando la cuenta…');
  try{
    const result=await authRequest('/auth/v1/signup',{email,password,data:{display_name:name}});
    registerForm.elements.password.value='';
    registerForm.elements['password-confirm'].value='';
    if(Array.isArray(result.user?.identities)&&result.user.identities.length===0){
      showMessage(registerMessage,'No se ha podido confirmar el registro. Si ya tenías una cuenta, utiliza «Iniciar sesión».');
    }else if(result.access_token){
      showMessage(registerMessage,'Cuenta creada. La identidad está autenticada; los permisos de FIA&CO siguen requiriendo autorización del CEO.','success');
    }else{
      showMessage(registerMessage,'Cuenta creada. Revisa tu correo y confirma la dirección antes de iniciar sesión. Mira también la carpeta de spam.','success');
    }
  }catch(error){
    showMessage(registerMessage,friendlyError(error),'error');
  }finally{
    button.disabled=false;
  }
});

loginForm.addEventListener('submit',async event=>{
  event.preventDefault();
  const data=new FormData(loginForm);
  const email=String(data.get('email')||'').trim().toLowerCase();
  const password=String(data.get('password')||'');
  if(!email||!password){
    showMessage(loginMessage,'Introduce tu correo y contraseña.','error');
    return;
  }
  const button=loginForm.querySelector('button[type="submit"]');
  button.disabled=true;
  showMessage(loginMessage,'Comprobando las credenciales…');
  try{
    const result=await authRequest('/auth/v1/token?grant_type=password',{email,password});
    if(!result.access_token||!result.user){
      showMessage(loginMessage,'No se ha podido validar la sesión.','error');
    }else{
      loginForm.elements.password.value='';
      showMessage(loginMessage,'Inicio de sesión correcto. Tu cuenta está verificada. Los permisos y el acceso operativo se habilitan por separado mediante autorización del CEO.','success');
    }
  }catch(error){
    showMessage(loginMessage,friendlyError(error),'error');
  }finally{
    button.disabled=false;
  }
});
