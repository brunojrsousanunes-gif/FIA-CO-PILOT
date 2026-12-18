import { SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY } from "./supabase-public-config.js";

const $ = (selector, root = document) => root.querySelector(selector);
const API_URL = `${SUPABASE_URL}/functions/v1/guest-collaboration`;
const ui = {
  entry: $("[data-entry]"),
  workspace: $("[data-workspace]"),
  redeemForm: $("[data-redeem-form]"),
  pin: $("#guest-pin"),
  entryStatus: $("[data-status]"),
  roleTitle: $("[data-role-title]"),
  operation: $("[data-operation-summary]"),
  eventsPanel: $("[data-events-panel]"),
  eventForm: $("[data-event-form]"),
  eventType: $("#guest-event-type"),
  note: $("#guest-event-note"),
  noteLabel: $("[data-note-label]"),
  uploadPanel: $("[data-upload-panel]"),
  uploadForm: $("[data-upload-form]"),
  file: $("#guest-file"),
  workspaceStatus: $("[data-workspace-status]"),
  endSession: $("[data-end-session]"),
};

let inviteToken = "";
let guestSession = null;
let pendingEventRequest = null;
const ROLE_LABELS = { seller: "Vendedor", carrier: "Transportista", buyer: "Comprador" };

function setStatus(element, message, kind = "") {
  element.textContent = message;
  element.className = kind ? `status ${kind}` : "status";
}
function storeSession(value) {
  // The bearer token exists only in this page's memory; it is never persisted.
  guestSession = value;
}
function clearSession() {
  guestSession = null;
  pendingEventRequest = null;
  ui.workspace.hidden = true;
  ui.entry.hidden = false;
}
async function request(action, payload = {}) {
  const response = await fetch(API_URL, {
    method: "POST",
    headers: {
      apikey: SUPABASE_PUBLISHABLE_KEY,
      "content-type": "application/json",
    },
    body: JSON.stringify({ action, ...payload }),
    cache: "no-store",
    credentials: "omit",
    redirect: "error",
    referrerPolicy: "no-referrer",
  });
  let data = {};
  try { data = await response.json(); } catch {}
  if (!response.ok) {
    const error = new Error(typeof data.error === "string" ? data.error : "REQUEST_FAILED");
    error.status = response.status;
    throw error;
  }
  return data;
}
function safeText(value, fallback = "No indicado") {
  return typeof value === "string" && value.trim() ? value.trim() : fallback;
}
function addSummaryItem(label, value) {
  const item = document.createElement("div");
  item.className = "summary-item";
  const caption = document.createElement("small");
  const content = document.createElement("strong");
  caption.textContent = label;
  content.textContent = safeText(value);
  item.append(caption, content);
  ui.operation.append(item);
}
function renderOperation(data) {
  const operation = data.operation || {};
  ui.operation.replaceChildren();
  addSummaryItem("Referencia", operation.reference);
  addSummaryItem("Operación", operation.title);
  addSummaryItem("Estado", operation.status);
  addSummaryItem("Tu papel", ROLE_LABELS[data.assigned_role] || data.assigned_role);
  addSummaryItem("Origen", operation.origin);
  addSummaryItem("Destino", operation.destination);
  addSummaryItem("Descripción", operation.item_description);
  ui.roleTitle.textContent = ROLE_LABELS[data.assigned_role] || "Participante";
  const actions = Array.isArray(data.allowed_actions) ? data.allowed_actions : [];
  const eventActions = actions.filter(action => action !== "UPLOAD_DELIVERY_PHOTO");
  ui.eventsPanel.hidden = eventActions.length === 0;
  ui.eventForm.hidden = eventActions.length === 0;
  ui.eventType.replaceChildren();
  for (const action of eventActions) {
    const option = document.createElement("option");
    option.value = action;
    option.textContent = ({
      "milestone.confirmed": "Confirmar hito asignado",
      "pickup.confirmed": "Confirmar recogida",
      "delivery.confirmed": "Confirmar entrega",
      "receipt.confirmed": "Confirmar recepción",
      "issue.reported": "Comunicar incidencia",
    })[action] || action;
    ui.eventType.append(option);
  }
  ui.uploadPanel.hidden = !actions.includes("UPLOAD_DELIVERY_PHOTO");
  ui.entry.hidden = true;
  ui.workspace.hidden = false;
  setStatus(ui.workspaceStatus, "Acceso activo. Tus acciones quedan registradas en el expediente.", "success");
  updateNoteRequirement();
}
async function loadGuestView() {
  if (!guestSession || new Date(guestSession.expiresAt).getTime() <= Date.now()) {
    clearSession();
    setStatus(ui.entryStatus, "La sesión ha caducado. Solicita una nueva invitación.", "error");
    return;
  }
  try {
    const data = await request("guest_view", { session_token: guestSession.token });
    renderOperation(data);
  } catch (error) {
    if (error.status === 401 || error.status === 403) {
      clearSession();
      setStatus(ui.entryStatus, "El acceso ha caducado, se ha revocado o la operación ya no está disponible.", "error");
      return;
    }
    setStatus(ui.workspaceStatus, "No se pudo consultar la operación. Inténtalo de nuevo.", "error");
  }
}
function updateNoteRequirement() {
  const issue = ui.eventType.value === "issue.reported";
  ui.note.required = issue;
  ui.noteLabel.textContent = issue ? "Describe brevemente la incidencia" : "Nota (opcional)";
  ui.note.placeholder = issue ? "Describe el problema sin incluir datos personales innecesarios." : "Añade solo la información necesaria.";
}
async function redeem(event) {
  event.preventDefault();
  if (!inviteToken) {
    setStatus(ui.entryStatus, "No se encuentra el enlace de invitación. Abre el enlace original.", "error");
    return;
  }
  const pin = ui.pin.value.trim();
  if (!/^\d{8}$/.test(pin)) {
    setStatus(ui.entryStatus, "El PIN debe tener exactamente ocho dígitos.", "error");
    return;
  }
  const button = ui.redeemForm.querySelector("button[type=submit]");
  button.disabled = true;
  setStatus(ui.entryStatus, "Validando invitación…");
  try {
    let data;
    try {
      data = await request("redeem_invitation", { token: inviteToken, pin });
    } catch (error) {
      if (error.message !== "INVITE_NOT_PENDING") throw error;
      // The original invitation link plus PIN rotates an active session after
      // reload; the previous in-memory bearer token becomes invalid.
      data = await request("resume_invitation", { token: inviteToken, pin });
    }
    inviteToken = "";
    storeSession({
      token: data.session_token,
      expiresAt: data.expires_at,
      role: data.role,
      operationId: data.operation_id,
    });
    ui.pin.value = "";
    await loadGuestView();
  } catch (error) {
    setStatus(ui.entryStatus,
      error.status === 429 ? "Se alcanzó el límite de intentos o reanudaciones. Solicita una nueva invitación."
        : error.status === 403 ? "La invitación ya no tiene autorización o la operación dejó de estar disponible."
        : error.status === 401 ? "El enlace o el PIN no son válidos, ya se utilizaron o han caducado."
        : "No se pudo validar la invitación. Comprueba el PIN e inténtalo de nuevo.",
      "error");
  } finally {
    button.disabled = false;
  }
}
async function submitEvent(event) {
  event.preventDefault();
  if (!guestSession) return;
  const eventType = ui.eventType.value;
  const note = ui.note.value.trim();
  const fingerprint = JSON.stringify({ eventType, note });
  if (!pendingEventRequest || pendingEventRequest.fingerprint !== fingerprint) {
    pendingEventRequest = { fingerprint, key: crypto.randomUUID() };
  }
  if (eventType === "issue.reported" && !note) {
    setStatus(ui.workspaceStatus, "Describe la incidencia antes de enviarla.", "error");
    return;
  }
  const button = ui.eventForm.querySelector("button[type=submit]");
  button.disabled = true;
  setStatus(ui.workspaceStatus, "Registrando acción…");
  try {
    await request("guest_event", {
      session_token: guestSession.token,
      event_type: eventType,
      ...(eventType === "issue.reported" ? { description: note } : { note }),
      request_key: pendingEventRequest.key,
    });
    ui.note.value = "";
    pendingEventRequest = null;
    setStatus(ui.workspaceStatus, "Acción registrada correctamente en el expediente.", "success");
  } catch (error) {
    if (error.status === 401 || error.status === 403) {
      clearSession();
      setStatus(ui.entryStatus, "La sesión ya no tiene acceso a esta operación.", "error");
    } else {
      setStatus(ui.workspaceStatus, "No se pudo registrar la acción. Comprueba el estado e inténtalo de nuevo.", "error");
    }
  } finally {
    button.disabled = false;
  }
}
async function uploadEvidence(event) {
  event.preventDefault();
  if (!guestSession) return;
  const file = ui.file.files?.[0];
  if (!file) {
    setStatus(ui.workspaceStatus, "Selecciona un archivo antes de subirlo.", "error");
    return;
  }
  if (file.size < 1 || file.size > 10 * 1024 * 1024) {
    setStatus(ui.workspaceStatus, "El archivo debe ocupar como máximo 10 MB.", "error");
    return;
  }
  const button = ui.uploadForm.querySelector("button[type=submit]");
  const form = new FormData();
  form.append("action", "guest_upload");
  form.append("session_token", guestSession.token);
  form.append("file", file);
  button.disabled = true;
  setStatus(ui.workspaceStatus, "Validando y subiendo evidencia…");
  try {
    const response = await fetch(API_URL, {
      method: "POST",
      headers: { apikey: SUPABASE_PUBLISHABLE_KEY },
      body: form,
      cache: "no-store",
      credentials: "omit",
      redirect: "error",
      referrerPolicy: "no-referrer",
    });
    let data = {};
    try { data = await response.json(); } catch {}
    if (!response.ok) {
      const error = new Error(typeof data.error === "string" ? data.error : "UPLOAD_FAILED");
      error.status = response.status;
      throw error;
    }
    ui.uploadForm.reset();
    setStatus(ui.workspaceStatus,
      "Evidencia recibida. Queda pendiente de revisión; todavía no se considera verificada.",
      "success");
  } catch (error) {
    if (error.status === 401 || error.status === 403) {
      clearSession();
      setStatus(ui.entryStatus, "La sesión ya no tiene acceso a esta operación.", "error");
    } else if (error.message === "DUPLICATE_EVIDENCE") {
      ui.uploadForm.reset();
      setStatus(ui.workspaceStatus, "Este mismo archivo ya estaba registrado en la operación.", "success");
    } else if (error.status === 429) {
      setStatus(ui.workspaceStatus, "Se ha alcanzado el límite de archivos de esta sesión.", "error");
    } else {
      setStatus(ui.workspaceStatus, "No se pudo subir el archivo. Comprueba el formato y el tamaño.", "error");
    }
  } finally {
    button.disabled = false;
  }
}
function initialize() {
  const params = new URLSearchParams(location.hash.replace(/^#/, ""));
  inviteToken = params.get("invite") || "";
  if (inviteToken) {
    history.replaceState(null, "", location.pathname + location.search);
    setStatus(ui.entryStatus, "Enlace reconocido. Introduce el PIN recibido por separado.");
  } else {
    setStatus(ui.entryStatus, "Abre el enlace original recibido y utiliza el PIN enviado por separado. Si ya accediste antes, podrás reanudar la sesión activa.");
  }
}
ui.redeemForm.addEventListener("submit", redeem);
ui.eventForm.addEventListener("submit", submitEvent);
ui.eventType.addEventListener("change", updateNoteRequirement);
ui.uploadForm.addEventListener("submit", uploadEvidence);
ui.endSession.addEventListener("click", () => {
  clearSession();
  setStatus(ui.entryStatus, "Sesión cerrada en este dispositivo. El propietario puede revocar el acceso desde FIA&CO.");
});
initialize();
