/* CPTrainPlan — interfaz web
 * Capa de presentación sobre la CLI de SWI-Prolog. No reimplementa reglas:
 * cada acción lanza `swipl src/main.pl <subcomando>` a través de /api/run y
 * pinta la salida. Las rutas y los archivos se gestionan en un solo sitio.
 */
"use strict";

/* ---------------- estado ---------------- */

const S = {
  defaults: null,
  cli: { ok: false, version: null, ruta: null },
  rutas: {},
  files: {},            // clave -> { existe, contenido }
  planes: [],
  plan: null,           // { data, archivo }
  planRun: null,        // última respuesta de la CLI para plan
  repRun: null,
  temas: [],
  temasRun: null,
  intentos: [],
  intentosRun: null,
  candidatos: [],
  candRun: null,
  catalogo: null,
  catRun: null,
  screen: "resumen",
  loaded: { temas: false, intentos: false, candidatos: false, catalogo: false },
  busy: {},
  planFilter: { tipo: "todos", pendientes: false },
  repFilter: { tipo: "todos", pendientes: false },
  temasFilter: "todos",
  temasQ: "",
  temasSolo: false,
  intFilter: "todos",
  intQ: "",
  editorFile: "prerrequisitos",
  editorDirty: false,
  fixtures: [],
  showPlans: false
};

const FILE_DEFS = [
  { key: "catalogo", label: "Catálogo", desc: "JSON de Codeforces", req: true, kind: "json" },
  { key: "prerrequisitos", label: "Prerrequisitos", desc: "tema,prerrequisito", req: true, kind: "csv" },
  { key: "historial", label: "Historial", desc: "problema,fecha,minutos,ayuda,resuelto", req: true, kind: "csv" },
  { key: "disponibilidad", label: "Disponibilidad", desc: "fecha,minutos", req: true, kind: "csv" },
  { key: "verificaciones", label: "Verificaciones", desc: "fecha,tema,problema,resultado", req: false, kind: "csv" },
  { key: "resueltos", label: "Resueltos", desc: "un id por línea", req: false, kind: "txt" },
  { key: "parametros", label: "Parámetros", desc: "config/parametros.pl", req: true, kind: "pl" }
];

const DATA_NAMES = {
  prerrequisitos: "prerrequisitos.csv",
  historial: "historial.csv",
  disponibilidad: "disponibilidad.csv",
  verificaciones: "verificaciones.csv",
  resueltos: "resueltos.txt",
  parametros: "parametros.pl"
};

const EDITOR_FILES = ["prerrequisitos", "historial", "disponibilidad", "verificaciones", "resueltos", "parametros"];

const PARAM_DESC = {
  ventana_estado: "Intentos recientes que se miran para el estado de un tema",
  debil_min_intentos: "Intentos mínimos para considerar un tema débil",
  debil_pct_fallos: "Porcentaje de fallos para marcar el tema como débil",
  dominado_min_intentos: "Intentos mínimos para considerar un tema dominado",
  dominado_max_fallos: "Fallos máximos en la ventana para dominar",
  temas_ignorados: "Etiquetas que no generan estado de tema",
  banda_nivel_min: "Margen inferior de rating alrededor del nivel",
  banda_nivel_max: "Margen superior de rating alrededor del nivel",
  tope_por_tema: "Máximo de candidatos por tema",
  tope_total_candidatos: "Máximo de candidatos por consulta",
  dias_por_defecto: "Días del plan cuando no se indica --dias",
  nivel_inicial: "Nivel de partida si el historial es corto",
  peso_debil: "Peso de los temas débiles al elegir",
  peso_banda: "Peso de la cercanía al nivel",
  peso_progresiva: "Peso de la dificultad progresiva",
  peso_variedad: "Peso de la variedad de temas",
  repaso_pct_max: "Cupo máximo de repaso por día (% de la disponibilidad)",
  simulacro_cada_dias: "Cada cuántos días se ancla un simulacro",
  simulacro_problemas: "Problemas por bloque de simulacro",
  simulacro_banda_min: "Rating mínimo alrededor del nivel en simulacros",
  simulacro_banda_max: "Rating máximo alrededor del nivel en simulacros",
  verificacion_cada_dias: "Cada cuántos días se ancla una verificación",
  verificacion_pct_x: "Duración de la verificación (% del límite)",
  verificacion_racha: "Aciertos seguidos para recuperar un tema tras un fallo"
};

const $ = (id) => document.getElementById(id);
const $$ = (sel) => Array.from(document.querySelectorAll(sel));
const pad = (n) => String(n).padStart(2, "0");
const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) => ({
  "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;"
}[c]));
const nf = new Intl.NumberFormat("es");
const num = (n) => nf.format(Number(n) || 0);

/* ---------------- utilidades ---------------- */

function todayISO() {
  const d = new Date();
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
}

function parseISO(iso) {
  if (!iso || !/^\d{4}-\d{2}-\d{2}$/.test(iso)) return null;
  const d = new Date(iso + "T00:00:00");
  return isNaN(d.getTime()) ? null : d;
}

function fmtDay(iso, withWeekday = true) {
  const d = parseISO(iso);
  if (!d) return iso || "—";
  const opts = withWeekday
    ? { weekday: "short", day: "numeric", month: "short" }
    : { day: "numeric", month: "short" };
  return new Intl.DateTimeFormat("es", opts).format(d);
}

function fmtLong(iso) {
  const d = parseISO(iso);
  if (!d) return iso || "—";
  return new Intl.DateTimeFormat("es", { day: "numeric", month: "long", year: "numeric" }).format(d);
}

function fmtBytes(n) {
  if (n == null) return "—";
  if (n < 1024) return n + " B";
  if (n < 1024 * 1024) return (n / 1024).toFixed(1) + " KB";
  return (n / (1024 * 1024)).toFixed(1) + " MB";
}

function fmtMs(ms) {
  if (ms == null) return "—";
  if (ms < 1000) return ms + " ms";
  return (ms / 1000).toFixed(1) + " s";
}

function weekdayShort(iso) {
  const d = parseISO(iso);
  if (!d) return "";
  return new Intl.DateTimeFormat("es", { weekday: "short" }).format(d);
}

function isTodayISO(iso) { return iso === todayISO(); }

function normTipo(t) {
  const s = String(t || "").toLowerCase();
  if (s === "verificación" || s === "verificacion") return "verificacion";
  return s;
}

const TIPO_LABEL = { nuevo: "Nuevo", repaso: "Repaso", simulacro: "Simulacro", verificacion: "Verificación" };
const ESTADO_LABEL = { hecho: "Hecho", pendiente: "Pendiente" };

function tipoBadge(tipo) {
  const t = normTipo(tipo);
  return `<span class="badge ${esc(t)}"><span class="dot"></span>${esc(TIPO_LABEL[t] || tipo || "—")}</span>`;
}

function estadoBadge(estado) {
  const e = estado === "hecho" ? "hecho" : "pendiente";
  return `<span class="badge ${e}">${e === "hecho" ? "Hecho" : "Pendiente"}</span>`;
}

function estadoTemaBadge(estado) {
  const e = String(estado || "sin_datos");
  const label = { debil: "Débil", en_progreso: "En progreso", dominado: "Dominado", sin_datos: "Sin datos" }[e] || e;
  return `<span class="badge ${esc(e)}"><span class="dot"></span>${esc(label)}</span>`;
}

function problemUrl(id) {
  const m = String(id || "").match(/^(\d+)([A-Za-z]\d*)$/);
  if (!m) return null;
  return `https://codeforces.com/problemset/problem/${m[1]}/${m[2].toUpperCase()}`;
}

function problemLink(id, name) {
  const url = problemUrl(id);
  const label = esc(name || id);
  if (!url) return `<span class="name">${label}</span>`;
  return `<a class="name" href="${esc(url)}" target="_blank" rel="noopener">${label}</a>`;
}

function externalIcon() {
  return `<svg width="10" height="10" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" style="vertical-align:-1px;color:var(--faint)"><path d="M14 4h6v6M20 4l-9 9"/><path d="M19 14v5a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2h5"/></svg>`;
}

function toast(title, body, kind = "") {
  const caja = $("toasts");
  const el = document.createElement("div");
  el.className = "toast " + kind;
  el.innerHTML = `<div class="t-title">${esc(title)}</div>${body ? `<div class="t-body">${esc(body)}</div>` : ""}`;
  caja.appendChild(el);
  setTimeout(() => { el.style.opacity = "0"; el.style.transition = "opacity 200ms"; }, 4200);
  setTimeout(() => el.remove(), 4500);
}

async function api(url, opts) {
  const r = await fetch(url, opts);
  const d = await r.json().catch(() => ({ error: "respuesta no JSON" }));
  if (!r.ok) throw new Error(d.error || `HTTP ${r.status}`);
  return d;
}

function setBusy(key, on) {
  S.busy[key] = on;
  $$(`[data-busy="${key}"]`).forEach((b) => { b.disabled = on; });
}
function busyBtn(btn, on, text) {
  if (!btn) return;
  if (on) {
    btn.dataset.label = btn.innerHTML;
    btn.disabled = true;
    btn.innerHTML = `<span class="loading" style="padding:0;gap:7px"><span class="bar" style="width:11px;height:11px"></span>${esc(text || "Ejecutando…")}</span>`;
  } else {
    btn.disabled = false;
    if (btn.dataset.label) btn.innerHTML = btn.dataset.label;
  }
}

function loadingHtml(text) {
  return `<div class="card"><div class="loading"><span class="bar"></span>${esc(text || "Ejecutando la CLI…")}</div></div>`;
}

function cliError(d, title) {
  const stderr = (d && d.stderr || "").trim();
  const line = stderr.split("\n").find((l) => /^error:/i.test(l.trim())) || stderr.split("\n")[0] || "sin mensaje";
  return `<div class="notice error">
    <svg><use href="#i-alert"/></svg>
    <div><b>${esc(title || "La CLI terminó con un error")}</b>
      <div style="margin-top:2px">${esc(line)}</div>
      ${stderr ? `<details class="raw"><summary>Ver stderr completo</summary><pre class="raw">${esc(stderr)}</pre></details>` : ""}
    </div></div>`;
}

function metaLine(d) {
  if (!d) return "";
  return `<div class="meta-line">
    <span class="${d.exit_code === 0 ? "ok" : "bad"}">exit ${esc(d.exit_code)}</span>
    <span>${esc(fmtMs(d.ms))}</span>
    <span>${esc((d.argv || []).join(" "))}</span>
  </div>`;
}

function rawDetails(d, label = "Ver salida cruda de la CLI") {
  if (!d) return "";
  return `<details class="raw"><summary>${esc(label)}</summary><pre class="raw">${esc(d.stdout || "(sin salida)")}</pre></details>`;
}

function copyText(text) {
  if (navigator.clipboard && window.isSecureContext) return navigator.clipboard.writeText(text);
  const ta = document.createElement("textarea");
  ta.value = text;
  ta.style.position = "fixed";
  ta.style.opacity = "0";
  document.body.appendChild(ta);
  ta.select();
  try { document.execCommand("copy"); } catch (e) { /* sin portapapeles */ }
  ta.remove();
  return Promise.resolve();
}

function download(text, name, type = "application/json") {
  const blob = new Blob([text], { type });
  const a = document.createElement("a");
  a.href = URL.createObjectURL(blob);
  a.download = name;
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(a.href), 1000);
}

function saveRutas() {
  try { localStorage.setItem("cptp.rutas", JSON.stringify(S.rutas)); } catch (e) { /* modo privado */ }
}
function readRutas() {
  try { return JSON.parse(localStorage.getItem("cptp.rutas") || "{}") || {}; } catch (e) { return {}; }
}

/* ---------------- arranque ---------------- */

async function boot() {
  try {
    const d = await api("/api/defaults");
    S.defaults = d;
    S.cli = d.cli || { ok: false };
    S.rutas = Object.assign({}, d.rutas, readRutas());
  } catch (e) {
    $("cli-dot").className = "dot bad";
    $("cli-title").textContent = "Sin servidor";
    $("cli-sub").textContent = e.message;
    $("ov").innerHTML = `<div class="notice error"><svg><use href="#i-alert"/></svg><div><b>No se pudo contactar con el servidor local.</b><div style="margin-top:2px">Arranca <code>python3 web/server.py --port 8791</code> y recarga.</div></div></div>`;
    return;
  }
  paintCli();
  initForms();
  bindEvents();
  renderDrawer();
  await Promise.all([loadData(), refreshPlanes()]);
  await loadLatestPlan();
  renderOverview();
  renderPlanFiles();
  syncOpcionales();
  route();
  if (S.files.temasOk) ensureTemas();
  if (S.files.historial.existe) ensureIntentos();
}

function paintCli() {
  const ok = !!S.cli.ok;
  $("cli-dot").className = "dot " + (ok ? "ok" : "bad");
  $("cli-title").textContent = ok ? "CLI lista" : "swipl no encontrado";
  const version = String(S.cli.version || "").match(/(\d+\.\d+\.\d+)/);
  $("cli-sub").textContent = ok ? `SWI-Prolog ${version ? version[1] : ""}`.trim() : "revisa el PATH";
}

async function loadData() {
  const keys = ["prerrequisitos", "historial", "disponibilidad", "verificaciones", "resueltos", "parametros"];
  await Promise.all(keys.map(async (key) => {
    try {
      const d = await api(`/api/leer?ruta=${encodeURIComponent(S.rutas[key] || "")}`);
      S.files[key] = { existe: !!d.existe, contenido: d.contenido || "", bytes: d.bytes || 0 };
    } catch (e) {
      S.files[key] = { existe: false, contenido: "", bytes: 0, error: e.message };
    }
  }));
  await checkCatalogo();
  S.files.temasOk = !!(S.files.prerrequisitos.existe && S.files.historial.existe);
  updateEditorReadOnly();
}

async function checkCatalogo() {
  try {
    const d = await api(`/api/existe?ruta=${encodeURIComponent(S.rutas.catalogo)}`);
    S.files.catalogo = { existe: !!d.existe, bytes: d.bytes || 0, contenido: "" };
  } catch (e) {
    S.files.catalogo = { existe: false, bytes: 0, contenido: "" };
  }
}

async function refreshPlanes() {
  try {
    const d = await api("/api/planes");
    S.planes = (d.planes || []).filter((p) => p && p.dias);
  } catch (e) {
    S.planes = [];
  }
  fillPlanSelects();
}

async function loadLatestPlan() {
  if (S.plan) return;
  const primero = S.planes.find((p) => p.dias > 0);
  if (!primero) return;
  try {
    const d = await api(`/api/plan?archivo=${encodeURIComponent(primero.archivo)}`);
    S.plan = { data: JSON.parse(d.contenido), archivo: d.archivo };
  } catch (e) { /* plan ilegible: se ignora */ }
}

function fillPlanSelects() {
  const sel = $("rep-vigente");
  if (!sel) return;
  const actual = sel.value;
  sel.innerHTML = S.planes.length
    ? `<option value="">Elegir plan guardado…</option>` + S.planes.map((p) => {
      const meta = [p.hoy || "sin fecha", p.dias + " días", p.items != null ? p.items + " problemas" : ""].filter(Boolean).join(" · ");
      return `<option value="${esc(p.archivo)}">${esc(p.nombre)} — ${esc(meta)}</option>`;
    }).join("")
    : `<option value="">No hay planes guardados</option>`;
  if (actual) sel.value = actual;
}

/* ---------------- router ---------------- */

const SCREENS = ["resumen", "plan", "replanificar", "temas", "intentos", "candidatos", "catalogo", "parametros", "datos"];

function route() {
  let name = (location.hash || "").replace(/^#\/?/, "").trim();
  if (!SCREENS.includes(name)) name = "resumen";
  go(name, false);
}

function go(name, updateHash = true) {
  if (!SCREENS.includes(name)) name = "resumen";
  S.screen = name;
  $$(".screen").forEach((s) => s.classList.add("hidden"));
  const sec = $("screen-" + name);
  if (sec) sec.classList.remove("hidden");
  $$(".nav-item").forEach((b) => b.classList.toggle("active", b.dataset.screen === name));
  if (updateHash && location.hash !== "#/" + name) {
    history.replaceState(null, "", "#/" + name);
  }
  window.scrollTo({ top: 0 });
  onEnter(name);
}

function onEnter(name) {
  if (name === "resumen") renderOverview();
  if (name === "plan") {
    renderPlanFiles();
    renderPlanEmptyOrSaved();
  }
  if (name === "replanificar") {
    fillPlanSelects();
    if (!S.repRun) renderRepEmpty();
  }
  if (name === "temas") ensureTemas();
  if (name === "intentos") ensureIntentos();
  if (name === "candidatos") ensureCandidatos();
  if (name === "catalogo") ensureCatalogo();
  if (name === "parametros") renderParametros();
  if (name === "datos") {
    renderDatosFiles();
    renderFixtures();
    if (!S.editorDirty) loadEditorContent();
  }
}

/* ---------------- datos derivados ---------------- */

function availability() {
  const text = (S.files.disponibilidad && S.files.disponibilidad.contenido) || "";
  const filas = [];
  for (const linea of text.split("\n")) {
    const t = linea.trim();
    if (!t || t.startsWith("#")) continue;
    const c = t.split(",").map((x) => x.trim());
    if (c.length < 2 || !/^\d{4}-\d{2}-\d{2}$/.test(c[0])) continue;
    const min = Number(c[1]);
    if (!Number.isFinite(min)) continue;
    filas.push({ fecha: c[0], minutos: min });
  }
  filas.sort((a, b) => a.fecha.localeCompare(b.fecha));
  return filas;
}

function parsePrerrequisitos() {
  const map = new Map();
  const text = (S.files.prerrequisitos && S.files.prerrequisitos.contenido) || "";
  for (const linea of text.split("\n")) {
    const t = linea.trim();
    if (!t || t.startsWith("#")) continue;
    const c = t.split(",").map((x) => x.trim());
    if (c.length < 2 || c[0].toLowerCase() === "tema") continue;
    if (!map.has(c[0])) map.set(c[0], []);
    map.get(c[0]).push(c[1]);
  }
  return map;
}

function planStats(plan) {
  const dias = (plan && plan.dias) || [];
  const items = dias.flatMap((d) => d.items || []);
  const byType = { nuevo: 0, repaso: 0, simulacro: 0, verificacion: 0 };
  let minutos = 0;
  for (const it of items) {
    byType[normTipo(it.tipo)] = (byType[normTipo(it.tipo)] || 0) + 1;
    minutos += Number(it.minutos) || 0;
  }
  return {
    dias: dias.length,
    conCarga: dias.filter((d) => Number(d.carga) > 0).length,
    items: items.length,
    minutos,
    hechos: items.filter((i) => i.estado === "hecho").length,
    pendientes: items.filter((i) => i.estado !== "hecho").length,
    byType,
    totalDisponible: dias.reduce((a, d) => a + (Number(d.disponible) || 0), 0)
  };
}

function currentPlanContext() {
  const p = S.plan && S.plan.data;
  if (!p) return null;
  return { plan: p, archivo: S.plan.archivo, stats: planStats(p) };
}

/* ---------------- RESUMEN ---------------- */

function renderOverview() {
  const ctx = currentPlanContext();
  const lede = $("ov-lede");
  const actions = $("ov-actions");
  const body = $("ov");

  if (!ctx) {
    lede.textContent = "Todavía no hay un plan guardado en datos/. Genera el primero o carga el juego de prueba.";
    actions.innerHTML = `<button class="btn ghost" data-demo>Juego de prueba</button>
      <button class="btn primary" data-goto="plan"><svg><use href="#i-play"/></svg>Generar plan</button>`;
    body.innerHTML = onboardingHtml();
    bindDynamic(body);
    return;
  }

  const { plan, archivo, stats } = ctx;
  const hoy = plan.hoy || (plan.dias && plan.dias[0] && plan.dias[0].fecha);
  lede.innerHTML = `Plan de <strong>${stats.dias} días</strong> desde ${esc(fmtLong(hoy))} · nivel <strong>${esc(plan.nivel ?? "—")}</strong> · ${stats.items} problemas programados.`;
  actions.innerHTML = `<button class="btn ghost" data-goto="replanificar"><svg><use href="#i-refresh"/></svg>Replanificar</button>
    <button class="btn primary" data-goto="plan">Abrir plan<svg><use href="#i-arrow-right"/></svg></button>`;

  const todayCard = overviewTodayCard(plan, stats);
  const readiness = readinessHtml(true);
  const strip = planStrip(plan, { archivo });
  const temasCard = overviewTemasHtml();
  const recientes = overviewIntentosHtml();

  const pct = stats.items ? Math.round((stats.hechos / stats.items) * 100) : 0;

  body.innerHTML = `
    <div class="kpis" style="margin-bottom:20px">
      <div class="kpi"><div class="k-label">Problemas en el plan</div><div class="k-value">${num(stats.items)}<span class="k-unit">total</span></div><div class="k-note">${stats.byType.nuevo} nuevos · ${stats.byType.repaso} repasos</div></div>
      <div class="kpi"><div class="k-label">Minutos planificados</div><div class="k-value">${num(stats.minutos)}<span class="k-unit">min</span></div><div class="k-note">de ${num(stats.totalDisponible)} min disponibles</div></div>
      <div class="kpi"><div class="k-label">Días con carga</div><div class="k-value">${stats.conCarga}<span class="k-unit">de ${stats.dias}</span></div><div class="k-note">${stats.dias - stats.conCarga} días de descanso</div></div>
      <div class="kpi"><div class="k-label">Avance</div><div class="k-value">${stats.hechos}<span class="k-unit">de ${stats.items}</span></div><div class="k-note">${pct}% marcado como hecho</div></div>
    </div>

    <div class="grid" style="margin-bottom:20px">
      <div class="col-7">${todayCard}</div>
      <div class="col-5">${readiness}</div>
    </div>

    ${strip}

    <div class="grid" style="margin-top:20px">
      <div class="col-6">${temasCard}</div>
      <div class="col-6">${recientes}</div>
    </div>`;
  bindDynamic(body);
}

function onboardingHtml() {
  const catalogo = S.files.catalogo && S.files.catalogo.existe;
  return `<div class="card" style="padding:26px">
    <div class="row" style="margin-bottom:6px"><span class="badge repaso"><span class="dot"></span>Primer arranque</span></div>
    <h2 style="font-size:19px;font-weight:600;margin:8px 0 6px">Del catálogo al plan de mañana</h2>
    <p class="muted" style="margin:0 0 20px;max-width:70ch">La aplicación lee el catálogo de Codeforces, tu historial y tu disponibilidad, y reparte problemas nuevos, repasos y eventos en un plan válido. Todo se ejecuta en local con SWI-Prolog.</p>
    <div class="grid" style="gap:14px">
      <div class="col-4">
        <div class="card tight" style="height:100%">
          <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" style="color:var(--faint)"><use href="#i-database"/></svg>
          <div class="strong" style="margin:8px 0 4px">Prepara las entradas</div>
          <p class="small muted" style="margin:0">Catálogo JSON, historial, disponibilidad y prerrequisitos. El juego de prueba ya trae todo.</p>
        </div>
      </div>
      <div class="col-4">
        <div class="card tight" style="height:100%">
          <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" style="color:var(--faint)"><use href="#i-play"/></svg>
          <div class="strong" style="margin:8px 0 4px">Genera el plan</div>
          <p class="small muted" style="margin:0">Elige hoy y el número de días. El nivel se deduce del historial si no lo fijas.</p>
        </div>
      </div>
      <div class="col-4">
        <div class="card tight" style="height:100%">
          <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" style="color:var(--faint)"><use href="#i-refresh"/></svg>
          <div class="strong" style="margin:8px 0 4px">Sigue y replanifica</div>
          <p class="small muted" style="margin:0">Revisa carga, temas débiles y avisos. Replanifica sin perder los días pasados.</p>
        </div>
      </div>
    </div>
    <div class="row" style="margin-top:20px">
      <button class="btn primary" data-goto="plan">Ir a Plan</button>
      <button class="btn" data-demo>Cargar juego de prueba</button>
      ${catalogo ? "" : `<button class="btn ghost" data-goto="datos">Subir catálogo</button>`}
    </div>
    <div style="margin-top:20px">${readinessCompact()}</div>
  </div>`;
}

function overviewTodayCard(plan, stats) {
  const hoy = todayISO();
  const dias = plan.dias || [];
  const fin = dias.length && dias[dias.length - 1].fecha < hoy;
  if (fin) {
    const ultimo = dias[dias.length - 1];
    return `<div class="card">
      <div class="card-head"><h2>Plan finalizado</h2><span class="sub">último día ${esc(fmtDay(ultimo.fecha))}</span></div>
      <div class="empty" style="padding:18px 0 6px;text-align:left;align-items:flex-start;border:0">
        <span class="title" style="font-size:15px">Hoy no hay nada programado</span>
        <p style="margin:4px 0 0">El plan cubrió del ${esc(fmtDay(dias[0].fecha))} al ${esc(fmtDay(ultimo.fecha))}. Replanifica desde hoy para recolocar los ${stats.pendientes} problemas pendientes, o genera un plan nuevo.</p>
      </div>
      <div class="row" style="padding-top:16px">
        <button class="btn primary" data-goto="replanificar">Replanificar desde hoy</button>
        <button class="btn ghost" data-goto="plan">Generar plan nuevo</button>
      </div>
    </div>`;
  }
  let dia = dias.find((d) => d.fecha === hoy);
  let etiqueta = "Hoy";
  if (!dia) {
    const futuros = dias.filter((d) => d.fecha > hoy && (d.items || []).length);
    const conItems = dias.filter((d) => (d.items || []).length);
    if (futuros.length) {
      dia = futuros[0];
      etiqueta = hoy > dias[dias.length - 1].fecha ? "El plan ya terminó" : "Próximo día con carga";
    } else {
      dia = conItems[conItems.length - 1];
      etiqueta = "Último día del plan";
    }
  }
  if (!dia) dia = dias[0];
  if (!dia) {
    return `<div class="card"><div class="card-head"><h2>Hoy</h2></div><div class="empty"><span class="title">El plan no tiene problemas</span><p>Regenera el plan con más días o revisa las entradas.</p></div></div>`;
  }
  const items = (dia.items || []).slice(0, 4);
  const pct = dia.disponible > 0 ? Math.min(100, Math.round((dia.carga / dia.disponible) * 100)) : 0;
  const filas = items.map((it) => itemHtml(it)).join("");
  return `<div class="card">
    <div class="card-head">
      <h2>${esc(etiqueta)}</h2>
      <span class="sub">${esc(fmtDay(dia.fecha))} · día ${esc(dia.dia)}</span>
      <div class="right">${esc(dia.carga)}/${esc(dia.disponible)} min · ${pct}%</div>
    </div>
    <ul class="items">${filas || `<li class="day-empty">Día de descanso, sin problemas asignados.</li>`}</ul>
    ${(dia.items || []).length > 4 ? `<div class="small faint" style="margin-top:8px">+${dia.items.length - 4} problemas más en este día</div>` : ""}
    <div style="padding-top:14px" class="row">
      <button class="btn sm" data-goto="plan">Ver plan completo<svg><use href="#i-arrow-right"/></svg></button>
      <span class="small faint">${stats.pendientes} pendientes en total</span>
    </div>
  </div>`;
}

function readinessCompact() {
  const faltan = FILE_DEFS.filter((f) => f.req && !(S.files[f.key] && S.files[f.key].existe));
  if (!faltan.length) {
    return `<div class="notice ok" style="font-size:11.5px"><svg><use href="#i-check-circle"/></svg>
      <div>Las ${FILE_DEFS.filter((f) => f.req).length} entradas requeridas están listas. <button class="link-btn" data-open-files>Revisar rutas</button></div>
    </div>`;
  }
  return `<div class="notice warn" style="font-size:11.5px"><svg><use href="#i-alert"/></svg>
    <div><b>Faltan ${faltan.length} entradas:</b> ${faltan.map((f) => `<code>${esc(S.rutas[f.key])}</code>`).join(", ")}.
    <button class="link-btn" data-open-files>Cambiar rutas</button></div>
  </div>`;
}

function readinessHtml(withCard = true) {
  const fila = (f) => {
    const st = S.files[f.key] || {};
    const ok = !!st.existe;
    const ruta = S.rutas[f.key] || "—";
    return `<div class="file-row">
      <svg><use href="#i-${f.kind === "json" ? "book" : "file"}"/></svg>
      <div><div class="file-name">${esc(f.label)}</div><div class="file-path" title="${esc(ruta)}">${esc(ruta.split("/").pop())}</div></div>
      <div class="file-state"><span class="dot ${ok ? "ok" : "bad"}"></span>${ok ? (st.bytes ? fmtBytes(st.bytes) : "listo") : "falta"}</div>
    </div>`;
  };
  const requeridos = FILE_DEFS.filter((f) => f.req);
  const opcionales = FILE_DEFS.filter((f) => !f.req);
  const filas = requeridos.map(fila).join("") +
    `<div class="optional-line">Opcionales: ${opcionales.map((f) => {
      const ok = S.files[f.key] && S.files[f.key].existe;
      return `<span class="${ok ? "" : "off"}">${esc(f.label)}</span>`;
    }).join(" · ")}</div>`;
  if (!withCard) {
    return `<div class="cardhead" style="margin-bottom:8px"><div class="small muted">Estado de los archivos</div></div><div class="file-list">${filas}</div>`;
  }
  return `<div class="card">
    <div class="card-head"><h2>Entradas</h2><span class="sub">datos/ · config/</span><div class="right"><button class="link-btn" data-open-files>Editar rutas</button></div></div>
    <div class="file-list">${filas}</div>
    <div class="row" style="margin-top:12px">
      <span class="small faint">CLI</span>
      <span class="small ${S.cli.ok ? "" : "muted"}">${S.cli.ok ? "disponible" : "no disponible"}</span>
      <span class="spacer"></span>
      <button class="btn sm ghost" data-goto="datos">Abrir Datos<svg><use href="#i-arrow-right"/></svg></button>
    </div>
  </div>`;
}

function overviewTemasHtml() {
  if (!S.temas.length) {
    return `<div class="card"><div class="card-head"><h2>Temas</h2></div>
      <div class="empty" style="padding:22px"><span class="title">Sin cálculo todavía</span><p>Se calculan al abrir Temas o cuando hay historial y prerrequisitos.</p>
      <div class="row"><button class="btn sm" data-goto="temas">Calcular temas</button></div></div></div>`;
  }
  const orden = { debil: 0, en_progreso: 1, sin_datos: 2, dominado: 3 };
  const top = S.temas.slice().sort((a, b) => (orden[a.estado] - orden[b.estado]) || (b.intentos - a.intentos)).slice(0, 5);
  const counts = countBy(S.temas, (t) => t.estado);
  return `<div class="card">
    <div class="card-head"><h2>Temas que piden trabajo</h2><div class="right">${counts.debil || 0} débiles · ${counts.en_progreso || 0} en progreso</div></div>
    <div class="file-list">
      ${top.map((t) => `<div class="file-row" style="grid-template-columns:minmax(0,1fr) auto">
        <div><div class="file-name">${esc(t.tema)}</div><div class="file-path">${t.intentos} intentos · ${t.trabajable === "si" ? "trabajable" : "bloqueado"}</div></div>
        ${estadoTemaBadge(t.estado)}
      </div>`).join("")}
    </div>
    <div class="row" style="margin-top:12px"><button class="btn sm ghost" data-goto="temas">Ver los ${S.temas.length} temas<svg><use href="#i-arrow-right"/></svg></button></div>
  </div>`;
}

function overviewIntentosHtml() {
  if (!S.intentos.length) {
    return `<div class="card"><div class="card-head"><h2>Actividad reciente</h2></div>
      <div class="empty" style="padding:22px"><span class="title">Aún no hay intentos cargados</span><p>El historial alimenta el nivel, los temas y los repasos.</p>
      <div class="row"><button class="btn sm" data-goto="datos">Editar historial</button></div></div></div>`;
  }
  const ultimos = S.intentos.slice().sort((a, b) => b.fecha.localeCompare(a.fecha)).slice(0, 4);
  return `<div class="card">
    <div class="card-head"><h2>Actividad reciente</h2><div class="right">${S.intentos.length} intentos</div></div>
    <div class="file-list">
      ${ultimos.map((i) => `<div class="file-row" style="grid-template-columns:minmax(0,1fr) auto">
        <div><div class="file-name">${problemLink(i.problema, i.problema)}</div><div class="file-path">${esc(i.fecha)} · ${i.motivos.length ? esc(i.motivos.join(", ")) : "sin motivo"}</div></div>
        <span class="badge ${i.veredicto === "acierto" ? "acierto" : "fallo"}"><span class="dot"></span>${esc(i.veredicto)}</span>
      </div>`).join("")}
    </div>
    <div class="row" style="margin-top:12px"><button class="btn sm ghost" data-goto="intentos">Ver todos<svg><use href="#i-arrow-right"/></svg></button></div>
  </div>`;
}

/* ---------------- piezas compartidas ---------------- */

function itemHtml(it) {
  const tipo = normTipo(it.tipo);
  const tags = (it.tags || []).slice(0, 4).map((t) => `<span class="tag">${esc(t)}</span>`).join(" ");
  const url = problemUrl(it.problema);
  return `<li class="item">
    <span class="item-mark ${esc(tipo)}"></span>
    <div class="item-body">
      <div class="item-title">
        <span class="pid">${esc(it.problema)}</span>
        ${problemLink(it.problema, it.nombre)}
        ${url ? `<span class="ext">${externalIcon()}</span>` : ""}
      </div>
      <div class="item-meta">
        <span>${esc(it.rating)} rating</span><span class="sep">/</span>
        <span>${esc(it.minutos)} min</span>
        ${tags ? `<span class="sep">/</span>${tags}` : ""}
      </div>
      ${it.motivo ? `<div class="item-why">${esc(it.motivo)}</div>` : ""}
    </div>
    <div class="item-side">${tipoBadge(tipo)}${estadoBadge(it.estado)}</div>
  </li>`;
}

function planStrip(plan, opts = {}) {
  const dias = plan.dias || [];
  if (!dias.length) return "";
  const maxDisp = Math.max(1, ...dias.map((d) => Number(d.disponible) || 0));
  const counts = { nuevo: 0, repaso: 0, simulacro: 0, verificacion: 0 };
  for (const d of dias) for (const it of d.items || []) counts[normTipo(it.tipo)]++;

  const barras = dias.map((d) => {
    const carga = Number(d.carga) || 0;
    const disp = Number(d.disponible) || 0;
    const alto = Math.max(carga > 0 ? 3 : 1, Math.round((carga / maxDisp) * 100));
    const segs = {};
    for (const it of d.items || []) {
      const t = normTipo(it.tipo);
      segs[t] = (segs[t] || 0) + (Number(it.minutos) || 0);
    }
    const total = Object.values(segs).reduce((a, b) => a + b, 0) || 1;
    const html = Object.entries(segs).map(([t, m]) =>
      `<span class="slice ${esc(t)}" style="height:${(m / total) * 100}%"></span>`).join("");
    return `<button class="strip-day ${carga > 0 ? "" : "zero"} ${isTodayISO(d.fecha) ? "today" : ""}"
        data-strip-day="${esc(d.dia)}" title="Día ${esc(d.dia)} · ${esc(d.fecha)} · ${esc(carga)}/${esc(disp)} min"
        aria-label="Día ${esc(d.dia)}, ${esc(fmtDay(d.fecha))}, ${esc(carga)} de ${esc(disp)} minutos">
        <span class="strip-val">${carga}</span>
        <span class="strip-bar" style="height:${alto}%">${html}</span>
      </button>`;
  }).join("");

  const etiquetas = dias.map((d) =>
    `<span class="${isTodayISO(d.fecha) ? "today" : ""}">${esc(d.dia)}</span>`).join("");

  const leyenda = Object.entries(TIPO_LABEL).filter(([t]) => counts[t] > 0).map(([t, label]) =>
    `<span class="lg"><span class="sw" style="background:var(--${t})"></span>${label} <span class="mono" style="color:var(--faint)">${counts[t]}</span></span>`).join("");

  return `<div class="card strip-card" style="margin-bottom:20px">
    <div class="card-head" style="margin-bottom:2px">
      <h2>Carga del plan</h2>
      <span class="sub">minutos por día</span>
      <div class="right">${opts.archivo ? esc(opts.archivo) : ""}</div>
    </div>
    <div class="strip" role="img" aria-label="Carga diaria del plan">${barras}</div>
    <div class="strip-days" aria-hidden="true">${etiquetas}</div>
    <div class="strip-legend">${leyenda || '<span class="lg">Sin problemas asignados</span>'}<span class="spacer"></span><span class="lg">Altura = carga sobre la mayor disponibilidad</span></div>
  </div>`;
}

function countBy(list, fn) {
  const out = {};
  for (const x of list) {
    const k = fn(x);
    out[k] = (out[k] || 0) + 1;
  }
  return out;
}

function planKpis(plan, stats) {
  const pct = stats.items ? Math.round((stats.hechos / stats.items) * 100) : 0;
  return `<div class="kpis" style="margin-bottom:20px">
    <div class="kpi"><div class="k-label">Problemas</div><div class="k-value">${num(stats.items)}</div><div class="k-note">${stats.byType.nuevo} nuevos · ${stats.byType.repaso} repasos</div></div>
    <div class="kpi"><div class="k-label">Minutos</div><div class="k-value">${num(stats.minutos)}<span class="k-unit">min</span></div><div class="k-note">disponibles ${num(stats.totalDisponible)}</div></div>
    <div class="kpi"><div class="k-label">Días con carga</div><div class="k-value">${stats.conCarga}<span class="k-unit">de ${stats.dias}</span></div><div class="k-note">${stats.byType.simulacro} simulacros · ${stats.byType.verificacion} verificaciones</div></div>
    <div class="kpi"><div class="k-label">Avance</div><div class="k-value">${stats.hechos}<span class="k-unit">de ${stats.items}</span></div><div class="k-note">${pct}% hecho</div></div>
  </div>`;
}

/* ---------------- PLAN ---------------- */

function syncOpcionales() {
  const pares = [
    ["plan-use-resueltos", "resueltos"],
    ["plan-use-verificaciones", "verificaciones"],
    ["rep-use-resueltos", "resueltos"],
    ["rep-use-verificaciones", "verificaciones"]
  ];
  for (const [id, key] of pares) {
    const el = $(id);
    if (!el) continue;
    const hay = !!(S.files[key] && S.files[key].existe);
    el.disabled = !hay;
    el.checked = hay;
    const label = el.closest("label");
    if (label) {
      label.classList.toggle("is-off", !hay);
      label.title = hay ? "" : `No existe ${S.rutas[key]}`;
    }
  }
}

function renderPlanFiles() {
  const caja = $("plan-files");
  if (!caja) return;
  caja.innerHTML = FILE_DEFS.filter((f) => f.req).map((f) => {
    const st = S.files[f.key] || {};
    return `<div class="file-row" style="grid-template-columns:10px minmax(0,1fr) auto;padding:5px 0;border-top:0">
      <span class="dot ${st.existe ? "ok" : "bad"}" style="margin-top:4px"></span>
      <span class="file-name" style="font-size:11.5px">${esc(f.label)}</span>
      <span class="file-path" style="max-width:150px;text-align:right" title="${esc(S.rutas[f.key] || "")}">${esc((S.rutas[f.key] || "").split("/").pop())}</span>
    </div>`;
  }).join("");
}

function renderPlanEmptyOrSaved() {
  if (S.planRun) { renderPlanResult(S.planRun, "generated"); return; }
  renderPlanAvailability();
  if (S.plan) { renderSavedPlan(S.plan.data, "plan"); return; }
  $("plan-result").innerHTML = `<div class="card" style="padding:0">
    <div class="empty" style="border:0">
      <svg><use href="#i-calendar"/></svg>
      <span class="title">Genera tu primer plan</span>
      <p>Elige la fecha de inicio y el número de días. El nivel se deduce del historial si lo dejas vacío.</p>
      <div class="row"><button class="btn primary" data-submit-plan>Generar plan</button><button class="btn ghost" data-goto="datos">Revisar datos</button></div>
    </div></div>`;
  bindDynamic($("plan-result"));
}

function renderSavedPlan(plan, screenKey) {
  const stats = planStats(plan);
  const archivo = S.plan.archivo;
  const html = planView(plan, {
    title: "Plan guardado",
    subtitle: archivo,
    meta: `hoy ${plan.hoy || "—"} · nivel ${plan.nivel ?? "—"}`,
    archivo,
    footerNote: `Este plan está en <code>${esc(archivo)}</code>. Genera uno nuevo con el formulario o replanifícalo.`,
    actions: `<button class="btn sm" data-download-plan><svg><use href="#i-download"/></svg>JSON</button>
      <button class="btn sm ghost" data-copy-plan><svg><use href="#i-copy"/></svg>Copiar</button>`,
    stats
  });
  const cont = screenKey === "plan" ? $("plan-result") : $("rep-result");
  cont.innerHTML = html;
  bindPlanView(cont, screenKey);
}

function planView(plan, opts) {
  const stats = opts.stats || planStats(plan);
  const avisos = (plan.avisos || []).filter(Boolean);
  const avisosHtml = avisos.length ? `<div class="notice warn" style="margin-bottom:14px">
    <svg><use href="#i-alert"/></svg><div><b>Avisos del plan</b><ul>${avisos.map((a) => `<li>${esc(a)}</li>`).join("")}</ul></div></div>` : "";
  const footer = opts.footerNote ? `<div class="notice info" style="margin-top:14px"><svg><use href="#i-info"/></svg><div>${opts.footerNote}</div></div>` : "";
  return `<div class="card" style="margin-bottom:20px">
      <div class="card-head">
        <h2>${esc(opts.title || "Plan")}</h2>
        <span class="sub">${esc(opts.subtitle || "")}</span>
        <div class="right">${esc(opts.meta || "")}</div>
      </div>
      <div class="row">${opts.actions || ""}</div>
    </div>
    ${avisosHtml}
    ${planKpis(plan, stats)}
    ${planStrip(plan, { archivo: opts.archivo || opts.subtitle })}
    <div id="plan-days-wrap"></div>
    ${footer}`;
}

function bindPlanView(cont, screenKey) {
  const plan = screenKey === "plan" ? (S.planRun ? S.planRun.plan : S.plan.data) : S.repRun.plan;
  renderPlanDays(cont, plan, screenKey);
  cont.querySelectorAll("[data-download-plan]").forEach((b) => b.onclick = () => downloadPlan(plan, screenKey));
  cont.querySelectorAll("[data-copy-plan]").forEach((b) => b.onclick = () => {
    copyText(JSON.stringify(plan, null, 2)).then(() => toast("JSON copiado", "El plan completo está en el portapapeles.", "ok"));
  });
  cont.querySelectorAll("[data-strip-day]").forEach((b) => b.onclick = () => {
    const target = cont.querySelector(`[data-day-id="${b.dataset.stripDay}"]`);
    if (!target) {
      // El día está filtrado: limpiar filtros y reintentar.
      if (screenKey === "plan") S.planFilter = { tipo: "todos", pendientes: false };
      else S.repFilter = { tipo: "todos", pendientes: false };
      renderPlanDays(cont, plan, screenKey);
      const again = cont.querySelector(`[data-day-id="${b.dataset.stripDay}"]`);
      if (again) again.scrollIntoView({ behavior: "smooth", block: "center" });
      return;
    }
    target.scrollIntoView({ behavior: "smooth", block: "center" });
    target.classList.remove("flash");
    void target.offsetWidth;
    target.classList.add("flash");
  });
}

function renderPlanDays(cont, plan, screenKey) {
  const wrap = cont.querySelector("#plan-days-wrap");
  if (!wrap) return;
  const filtro = screenKey === "plan" ? S.planFilter : S.repFilter;
  const stats = planStats(plan);
  const counts = stats.byType;
  const chips = [["todos", "Todo", stats.items],
    ["nuevo", "Nuevos", counts.nuevo],
    ["repaso", "Repasos", counts.repaso],
    ["simulacro", "Simulacros", counts.simulacro],
    ["verificacion", "Verificaciones", counts.verificacion]];

  const diasHtml = (plan.dias || []).map((dia) => {
    const items = (dia.items || []).filter((it) => {
      if (filtro.tipo !== "todos" && normTipo(it.tipo) !== filtro.tipo) return false;
      if (filtro.pendientes && it.estado === "hecho") return false;
      return true;
    });
    const totalDia = (dia.items || []).length;
    const carga = Number(dia.carga) || 0;
    const disp = Number(dia.disponible) || 0;
    const pct = disp > 0 ? Math.min(100, Math.round((carga / disp) * 100)) : 0;
    const claseBarra = disp > 0 && carga > disp ? "over" : (pct >= 95 ? "full" : "");
    const conservado = optsFechaConservada(screenKey, plan, dia);
    if (carga === 0 && totalDia === 0) {
      return `<div class="day rest ${isTodayISO(dia.fecha) ? "is-today" : ""}" data-day-id="${esc(dia.dia)}">
        <div><div class="day-num">Día ${esc(dia.dia)}</div><div class="day-date">${esc(dia.fecha)}</div><div class="day-weekday">${esc(weekdayShort(dia.fecha))}</div></div>
        <div class="day-empty">Descanso · ${disp ? disp + " min disponibles" : "sin disponibilidad"}</div>
        <div class="day-load"><span class="big">0/${esc(disp)}</span><span>min</span></div>
      </div>`;
    }
    const itemsHtml = items.length
      ? items.map(itemHtml).join("")
      : `<li class="day-empty">Sin problemas con este filtro${totalDia ? ` · ${totalDia} en el día` : ""}</li>`;
    return `<div class="day ${isTodayISO(dia.fecha) ? "is-today" : ""}" data-day-id="${esc(dia.dia)}">
      <div>
        <div class="day-num">Día ${esc(dia.dia)}</div>
        <div class="day-date">${esc(dia.fecha)}</div>
        <div class="day-weekday">${esc(weekdayShort(dia.fecha))}</div>
        ${conservado ? `<span class="badge pendiente" style="margin-top:6px">Registro</span>` : ""}
      </div>
      <div><ul class="items">${itemsHtml}</ul></div>
      <div class="day-load">
        <div><span class="big">${esc(carga)}/${esc(disp)}</span> <span class="pct">${disp ? pct + "%" : ""}</span></div>
        <div class="load-bar"><i class="${claseBarra}" style="width:${pct}%"></i></div>
      </div>
    </div>`;
  }).join("");

  const preserved = screenKey === "replanificar" && S.repRun && S.repRun.hoy
    ? (plan.dias || []).filter((d) => d.fecha < S.repRun.hoy).length : 0;

  wrap.innerHTML = `<div class="card" style="padding:16px 18px">
    <div class="row" style="margin-bottom:6px">
      <div class="chips">${chips.map(([t, label, n]) => `<button class="chip ${filtro.tipo === t ? "active" : ""}" data-plan-filter="${t}">${label}<span class="n">${n}</span></button>`).join("")}</div>
      <label class="check" style="margin-left:auto"><input type="checkbox" data-plan-pending ${filtro.pendientes ? "checked" : ""}><span>Solo pendientes</span></label>
    </div>
    ${preserved ? `<div class="small faint" style="margin:6px 0 4px">${preserved} días conservados como registro (anteriores a ${esc(S.repRun.hoy)}).</div>` : ""}
    <div id="days">${diasHtml}</div>
  </div>`;

  wrap.querySelectorAll("[data-plan-filter]").forEach((b) => b.onclick = () => {
    if (screenKey === "plan") S.planFilter.tipo = b.dataset.planFilter;
    else S.repFilter.tipo = b.dataset.planFilter;
    renderPlanDays(cont, plan, screenKey);
  });
  const chk = wrap.querySelector("[data-plan-pending]");
  if (chk) chk.onchange = () => {
    if (screenKey === "plan") S.planFilter.pendientes = chk.checked;
    else S.repFilter.pendientes = chk.checked;
    renderPlanDays(cont, plan, screenKey);
  };
}

function optsFechaConservada(screenKey, plan, dia) {
  if (screenKey !== "replanificar") return false;
  return S.repRun && S.repRun.hoy && dia.fecha < S.repRun.hoy;
}

function revealResult(cont) {
  const r = cont.getBoundingClientRect();
  if (r.top > window.innerHeight - 120 || r.top < 0) {
    cont.scrollIntoView({ behavior: "smooth", block: "start" });
  }
}

function downloadPlan(plan, screenKey) {
  const nombre = screenKey === "plan"
    ? (($("plan-salida") && $("plan-salida").value.trim()) || "plan.json")
    : (($("rep-salida") && $("rep-salida").value.trim()) || "plan_replan.json");
  download(JSON.stringify(plan, null, 2), nombre.replace(/\.json$/i, "") + ".json");
}

/* ---------- ejecutar plan ---------- */

function planOptions() {
  const opts = {
    hoy: $("plan-hoy").value.trim(),
    dias: $("plan-dias").value.trim(),
    nivel: $("plan-nivel").value.trim(),
    catalogo: S.rutas.catalogo,
    prerrequisitos: S.rutas.prerrequisitos,
    historial: S.rutas.historial,
    disponibilidad: S.rutas.disponibilidad,
    parametros: S.rutas.parametros
  };
  if ($("plan-use-resueltos").checked) opts.resueltos = S.rutas.resueltos;
  if ($("plan-use-verificaciones").checked) opts.verificaciones = S.rutas.verificaciones;
  if ($("plan-save").checked) {
    const n = $("plan-salida").value.trim();
    if (n) opts.salida = n;
  }
  return opts;
}

async function runPlan() {
  if (S.busy.plan) return;
  const opts = planOptions();
  if (!opts.hoy) {
    toast("Falta la fecha", "--hoy es obligatorio para generar el plan.", "warn");
    $("plan-hoy").focus();
    return;
  }
  const av = availability();
  if (av.length && !av.some((d) => d.fecha === opts.hoy)) {
    toast("Fecha fuera de la disponibilidad", `No hay fila para ${opts.hoy} en ${S.rutas.disponibilidad}.`, "warn");
  }
  S.busy.plan = true;
  busyBtn($("plan-submit"), true, "Generando…");
  $("plan-result").innerHTML = loadingHtml("Generando el plan (voraz por pases)…");
  try {
    const d = await api("/api/run", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ subcommand: "plan", options: opts })
    });
    let plan = null;
    if (d.salida_contenido) {
      try { plan = JSON.parse(d.salida_contenido); } catch (e) { plan = null; }
    }
    if (!plan && d.exit_code === 0) plan = parsePlanText(d.stdout, opts);
    if (!plan) {
      $("plan-result").innerHTML = cliError(d, "No se pudo generar el plan") + rawDetails(d);
      return;
    }
    plan.avisos = plan.avisos || [];
    for (const l of (d.stderr || "").split("\n")) {
      const t = l.trim();
      if (/^aviso:/i.test(t)) plan.avisos.push(t.replace(/^aviso:\s*/i, ""));
    }
    S.planRun = { plan, archivo: d.salida_ruta || null, cli: d, options: opts };
    renderPlanResult(d);
    revealResult($("plan-result"));
    if (d.exit_code === 0) {
      toast("Plan generado", `${plan.dias.length} días · ${planStats(plan).items} problemas.`, "ok");
      await refreshPlanes();
    } else {
      toast("El plan terminó con errores", "Revisa los avisos y el stderr.", "warn");
    }
  } catch (e) {
    $("plan-result").innerHTML = `<div class="notice error"><svg><use href="#i-alert"/></svg><div><b>Error de red</b><div>${esc(e.message)}</div></div></div>`;
  } finally {
    S.busy.plan = false;
    busyBtn($("plan-submit"), false);
  }
}

function renderPlanResult(d, mode = "generated") {
  const run = S.planRun;
  if (!run) return;
  const plan = run.plan;
  const stats = planStats(plan);
  const guardado = run.cli && run.cli.salida_ruta
    ? `Guardado en <code>${esc(run.cli.salida_ruta)}</code>.`
    : "Sin archivo de salida: el plan solo vive en esta vista.";
  const errores = d && d.exit_code !== 0 ? cliError(d, "La CLI terminó con errores") : "";
  const html = (errores || "") + planView(plan, {
    title: mode === "saved" ? "Plan guardado" : "Plan generado",
    subtitle: run.archivo || "",
    meta: `hoy ${plan.hoy || run.options.hoy || "—"} · nivel ${plan.nivel ?? "—"} · ${fmtMs(d && d.ms)}`,
    footerNote: guardado,
    actions: `<button class="btn sm" data-download-plan><svg><use href="#i-download"/></svg>Descargar JSON</button>
      <button class="btn sm ghost" data-copy-plan><svg><use href="#i-copy"/></svg>Copiar</button>
      ${d ? `<span class="small faint">${esc(fmtMs(d.ms))} · exit ${esc(d.exit_code)}</span>` : ""}`,
    stats
  }) + (d ? `<div class="card tight">${metaLine(d)}${rawDetails(d)}</div>` : "");

  $("plan-result").innerHTML = html;
  bindPlanView($("plan-result"), "plan");
  const btn = $("plan-load-btn");
  if (btn) btn.classList.remove("hidden");
}

/* ---------- plan guardado / historial ---------- */

function renderPlanList() {
  const cont = $("plan-result");
  const rows = S.planes.map((p) => `<div class="file-row">
    <svg><use href="#i-file"/></svg>
    <div><div class="file-name">${esc(p.nombre)}</div><div class="file-path">${esc(p.hoy || "sin hoy")} · nivel ${esc(p.nivel ?? "—")} · ${esc(p.dias)} días · ${esc(p.items ?? "—")} problemas</div></div>
    <div class="row" style="gap:6px">
      <button class="btn sm" data-open-plan="${esc(p.archivo)}">Abrir</button>
      <span class="file-state">${fmtBytes(p.bytes)}</span>
    </div>
  </div>`).join("");
  cont.innerHTML = `<div class="card">
    <div class="card-head"><h2>Planes guardados</h2><span class="sub">datos/*.json</span><div class="right"><button class="link-btn" data-close-plans>Cerrar</button></div></div>
    ${S.planes.length ? `<div class="file-list">${rows}</div>` : `<div class="empty"><span class="title">No hay planes guardados</span><p>Genera uno con «Guardar el JSON» activado.</p></div>`}
  </div>`;
  cont.querySelectorAll("[data-open-plan]").forEach((b) => b.onclick = async () => {
    try {
      const archivo = b.dataset.openPlan;
      const d = await api(`/api/plan?archivo=${encodeURIComponent(archivo)}`);
      const data = JSON.parse(d.contenido);
      S.plan = { data, archivo: d.archivo };
      S.planRun = null;
      renderSavedPlan(data, "plan");
      toast("Plan cargado", d.archivo, "ok");
    } catch (e) {
      toast("No se pudo abrir el plan", e.message, "error");
    }
  });
  const close = cont.querySelector("[data-close-plans]");
  if (close) close.onclick = () => { renderPlanEmptyOrSaved(); };
}

/* ---------- replanificar ---------- */

function renderRepEmpty() {
  const cont = $("rep-result");
  if (!cont) return;
  cont.innerHTML = `<div class="card" style="padding:0">
    <div class="empty" style="border:0">
      <svg><use href="#i-refresh"/></svg>
      <span class="title">Elige el plan vigente</span>
      <p>Replanificar conserva los días anteriores a la fecha indicada y recoloca los ítems pendientes.</p>
      ${S.planes.length ? `<div class="row"><button class="btn" data-pick-plan="${esc(S.planes[0].archivo)}">Usar ${esc(S.planes[0].nombre)}</button></div>` : `<p class="small faint">No hay planes guardados todavía.</p>`}
    </div></div>`;
  cont.querySelectorAll("[data-pick-plan]").forEach((b) => b.onclick = () => {
    $("rep-vigente").value = b.dataset.pickPlan;
    $("rep-vigente-manual").value = b.dataset.pickPlan;
    $("rep-hoy").focus();
  });
}

async function runReplan() {
  if (S.busy.rep) return;
  const vigente = ($("rep-vigente").value || "").trim() || $("rep-vigente-manual").value.trim();
  const hoy = $("rep-hoy").value.trim();
  if (!vigente) { toast("Falta el plan vigente", "Elige un plan guardado o escribe su ruta.", "warn"); $("rep-vigente").focus(); return; }
  if (!hoy) { toast("Falta la fecha", "--hoy es obligatorio para replanificar.", "warn"); $("rep-hoy").focus(); return; }
  const opts = {
    "plan-vigente": vigente, hoy,
    dias: $("rep-dias").value.trim(),
    nivel: $("rep-nivel").value.trim(),
    catalogo: S.rutas.catalogo,
    prerrequisitos: S.rutas.prerrequisitos,
    historial: S.rutas.historial,
    disponibilidad: S.rutas.disponibilidad,
    parametros: S.rutas.parametros
  };
  if ($("rep-use-resueltos").checked) opts.resueltos = S.rutas.resueltos;
  if ($("rep-use-verificaciones").checked) opts.verificaciones = S.rutas.verificaciones;
  if ($("rep-save").checked && $("rep-salida").value.trim()) opts.salida = $("rep-salida").value.trim();

  S.busy.rep = true;
  busyBtn($("rep-submit"), true, "Replanificando…");
  $("rep-result").innerHTML = loadingHtml("Recalculando los días restantes…");
  try {
    const d = await api("/api/run", {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ subcommand: "replanificar", options: opts })
    });
    let plan = null;
    if (d.salida_contenido) {
      try { plan = JSON.parse(d.salida_contenido); } catch (e) { plan = null; }
    }
    if (!plan && d.exit_code === 0) plan = parsePlanText(d.stdout, opts);
    if (!plan) {
      $("rep-result").innerHTML = cliError(d, "No se pudo replanificar") + rawDetails(d);
      return;
    }
    plan.avisos = plan.avisos || [];
    for (const l of (d.stderr || "").split("\n")) {
      const t = l.trim();
      if (/^aviso:/i.test(t)) plan.avisos.push(t.replace(/^aviso:\s*/i, ""));
    }
    const preserved = plan.dias.filter((x) => x.fecha < hoy).length;
    S.repRun = { plan, cli: d, hoy, archivo: d.salida_ruta || null };
    const stats = planStats(plan);
    const html = (d.exit_code !== 0 ? cliError(d, "La CLI terminó con errores") : "") + planView(plan, {
      title: "Plan replanificado",
      subtitle: d.salida_ruta || "",
      meta: `hoy ${hoy} · nivel ${plan.nivel ?? "—"} · ${preserved} días conservados`,
      footerNote: `Se conservaron <b>${preserved} días</b> anteriores a ${esc(hoy)}; ${stats.pendientes} ítems quedan pendientes en los días restantes.${d.salida_ruta ? ` Guardado en <code>${esc(d.salida_ruta)}</code>.` : ""}`,
      actions: `<button class="btn sm" data-download-plan><svg><use href="#i-download"/></svg>Descargar JSON</button>
        <button class="btn sm ghost" data-copy-plan><svg><use href="#i-copy"/></svg>Copiar</button>`
    }) + `<div class="card tight">${metaLine(d)}${rawDetails(d)}</div>`;
    $("rep-result").innerHTML = html;
    bindPlanView($("rep-result"), "replanificar");
    revealResult($("rep-result"));
    await refreshPlanes();
    toast("Plan replanificado", `${preserved} días conservados · ${stats.items} problemas.`, "ok");
  } catch (e) {
    $("rep-result").innerHTML = `<div class="notice error"><svg><use href="#i-alert"/></svg><div><b>Error de red</b><div>${esc(e.message)}</div></div></div>`;
  } finally {
    S.busy.rep = false;
    busyBtn($("rep-submit"), false);
  }
}

/* ---------- parseo de la salida de texto del plan ---------- */

function parsePlanText(texto, opts) {
  const dias = [];
  let actual = null, item = null;
  for (const linea of String(texto || "").split("\n")) {
    const md = linea.match(/^D[ií]a\s+(\d+)\s*\(([^)]+)\):\s*(\d+)\/(\d+)\s*minutos\s*$/);
    if (md) {
      actual = { dia: Number(md[1]), fecha: md[2], carga: Number(md[3]), disponible: Number(md[4]), items: [] };
      dias.push(actual); item = null; continue;
    }
    const mi = linea.match(/^ {2}(\S+)\s+(.*?)\s+(\d+)\s+(\d+)\s+(https?:\/\/\S+)\s*$/);
    if (mi && actual) {
      item = { problema: mi[1], nombre: mi[2], rating: Number(mi[3]), minutos: Number(mi[4]), enlace: mi[5], tags: [], tipo: "nuevo", estado: "pendiente", motivo: "" };
      actual.items.push(item); continue;
    }
    const mm = linea.match(/^ {4}(.+)$/);
    if (mm && item) item.motivo = mm[1];
  }
  if (!dias.length) return null;
  return { hoy: opts.hoy, nivel: opts.nivel ? Number(opts.nivel) : null, dias, avisos: [] };
}

/* ---------------- TEMAS ---------------- */

function ensureTemas(force = false) {
  if (S.busy.temas) return;
  if (!force && S.loaded.temas) { renderTemas(); return; }
  if (!S.files.prerrequisitos.existe || !S.files.historial.existe) {
    $("temas-body").innerHTML = missingInputsHtml("temas");
    return;
  }
  loadTemas(force);
}

async function loadTemas(force) {
  S.busy.temas = true;
  if (S.screen === "temas") $("temas-body").innerHTML = loadingHtml("Deduciendo el estado de los temas…");
  try {
    const d = await api("/api/run", {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ subcommand: "temas", options: {
        catalogo: S.rutas.catalogo, prerrequisitos: S.rutas.prerrequisitos,
        historial: S.rutas.historial, parametros: S.rutas.parametros
      } })
    });
    S.temasRun = d;
    S.temas = parseTemas(d.stdout);
    S.loaded.temas = d.exit_code === 0;
    if (d.exit_code !== 0) {
      if (S.screen === "temas") $("temas-body").innerHTML = cliError(d, "No se pudieron calcular los temas") + rawDetails(d);
      return;
    }
    if (S.screen === "temas") renderTemas();
    if (S.screen === "resumen") renderOverview();
  } catch (e) {
    if (S.screen === "temas") $("temas-body").innerHTML = `<div class="notice error"><svg><use href="#i-alert"/></svg><div>${esc(e.message)}</div></div>`;
  } finally {
    S.busy.temas = false;
  }
}

function parseTemas(stdout) {
  const out = [];
  for (const l of String(stdout || "").split("\n")) {
    const m = l.match(/^tema:\s*(.+?)\s+estado:\s*(\S+)\s+intentos:\s*(\d+)\s+trabajable:\s*(\S+)/);
    if (!m) continue;
    out.push({ tema: m[1], estado: m[2], intentos: Number(m[3]), trabajable: m[4] });
  }
  return out;
}

function renderTemas() {
  if (!S.temas.length) {
    $("temas-body").innerHTML = `<div class="empty"><span class="title">Sin temas</span><p>El catálogo no tiene etiquetas o el historial está vacío.</p></div>`;
    return;
  }
  const counts = { debil: 0, en_progreso: 0, dominado: 0, sin_datos: 0 };
  for (const t of S.temas) counts[t.estado] = (counts[t.estado] || 0) + 1;
  const total = S.temas.length;
  const conHistorial = total - (counts.sin_datos || 0);
  $("temas-lede").innerHTML = `${conHistorial} de ${total} temas tienen historial. ` +
    `${counts.debil || 0} en estado débil y ${counts.en_progreso || 0} en progreso.`;

  // Distribución
  const orden = ["debil", "en_progreso", "dominado", "sin_datos"];
  const labels = { debil: "Débil", en_progreso: "En progreso", dominado: "Dominado", sin_datos: "Sin datos" };
  $("temas-dist").innerHTML = `<div class="dist">${orden.map((k) => counts[k] ? `<i class="${k}" style="width:${(counts[k] / total) * 100}%"></i>` : "").join("")}</div>`;
  $("temas-dist-sub").textContent = `${total} temas en el catálogo`;
  $("temas-dist-legend").innerHTML = orden.filter((k) => counts[k]).map((k) =>
    `<span class="badge ${k}"><span class="dot"></span>${labels[k]} ${counts[k]}</span>`).join(" ");

  // Filtros
  $("temas-filtros").innerHTML = [["todos", "Todos", total], ...orden.map((k) => [k, labels[k], counts[k] || 0])]
    .map(([k, label, n]) => `<button class="chip ${S.temasFilter === k ? "active" : ""}" data-tema-filter="${k}">${label}<span class="n">${n}</span></button>`).join("");

  const pre = parsePrerrequisitos();
  const q = S.temasQ.toLowerCase();
  const ordenPeso = { debil: 0, en_progreso: 1, sin_datos: 2, dominado: 3 };
  const lista = S.temas
    .filter((t) => (S.temasFilter === "todos" || t.estado === S.temasFilter)
      && (!S.temasSolo || t.trabajable === "si")
      && (!q || t.tema.toLowerCase().includes(q)))
    .sort((a, b) => (ordenPeso[a.estado] - ordenPeso[b.estado]) || (b.intentos - a.intentos) || a.tema.localeCompare(b.tema));

  if (!lista.length) {
    $("temas-body").innerHTML = `<div class="empty"><span class="title">Ningún tema con estos filtros</span><p>Prueba con otro estado o limpia la búsqueda.</p></div>`;
    return;
  }

  $("temas-body").innerHTML = `<div class="tema-grid">${lista.map((t) => {
    const reqs = pre.get(t.tema) || [];
    const trab = t.trabajable === "si";
    return `<div class="tema ${trab ? "" : "locked"}">
      <div class="tema-top"><span class="tema-name">${esc(t.tema)}</span>${estadoTemaBadge(t.estado)}</div>
      <div class="tema-meta"><span><b>${t.intentos}</b> intentos</span><span>${trab ? "trabajable" : "bloqueado"}</span></div>
      ${reqs.length ? `<div class="tema-prereq">requiere ${reqs.map((r) => `<span class="tag">${esc(r)}</span>`).join(" ")}</div>` : ""}
    </div>`;
  }).join("")}</div>`;

  $("temas-filtros").querySelectorAll("[data-tema-filter]").forEach((b) => b.onclick = () => {
    S.temasFilter = b.dataset.temaFilter;
    renderTemas();
  });
}

function missingInputsHtml(que) {
  const faltan = [];
  if (!S.files.prerrequisitos.existe) faltan.push(S.rutas.prerrequisitos);
  if (!S.files.historial.existe) faltan.push(S.rutas.historial);
  if (que === "intentos" && !S.files.historial.existe) faltan.push(S.rutas.historial);
  const uniq = [...new Set(faltan)];
  return `<div class="empty">
    <svg><use href="#i-folder"/></svg>
    <span class="title">Faltan archivos de entrada</span>
    <p>La CLI necesita ${uniq.map((x) => `<code>${esc(x)}</code>`).join(" y ")}. Carga el juego de prueba o edita las rutas.</p>
    <div class="row"><button class="btn" data-demo>Cargar juego de prueba</button><button class="btn ghost" data-open-files>Revisar rutas</button></div>
  </div>`;
}

/* ---------------- INTENTOS ---------------- */

function ensureIntentos(force = false) {
  if (S.busy.intentos) return;
  if (!force && S.loaded.intentos) { renderIntentos(); return; }
  if (!S.files.historial.existe) {
    $("int-body").innerHTML = missingInputsHtml("intentos");
    $("int-kpis").innerHTML = "";
    return;
  }
  loadIntentos(force);
}

async function loadIntentos(force) {
  S.busy.intentos = true;
  if (S.screen === "intentos") $("int-body").innerHTML = loadingHtml("Leyendo el historial…");
  try {
    const d = await api("/api/run", {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ subcommand: "intentos", options: {
        catalogo: S.rutas.catalogo, historial: S.rutas.historial, parametros: S.rutas.parametros
      } })
    });
    S.intentosRun = d;
    S.intentos = parseIntentos(d.stdout);
    S.loaded.intentos = d.exit_code === 0;
    if (d.exit_code !== 0) {
      if (S.screen === "intentos") $("int-body").innerHTML = cliError(d, "No se pudieron leer los intentos") + rawDetails(d);
      return;
    }
    if (S.screen === "intentos") renderIntentos();
    if (S.screen === "resumen") renderOverview();
  } catch (e) {
    if (S.screen === "intentos") $("int-body").innerHTML = `<div class="notice error"><svg><use href="#i-alert"/></svg><div>${esc(e.message)}</div></div>`;
  } finally {
    S.busy.intentos = false;
  }
}

function parseIntentos(stdout) {
  const out = [];
  for (const l of String(stdout || "").split("\n")) {
    const t = l.trim();
    if (!t) continue;
    const c = t.split(",").map((x) => x.trim());
    if (c.length < 3) continue;
    out.push({ fecha: c[0], problema: c[1], veredicto: c[2], motivos: c.slice(3).filter(Boolean) });
  }
  return out;
}

function renderIntentos() {
  const total = S.intentos.length;
  const aciertos = S.intentos.filter((i) => i.veredicto === "acierto").length;
  const fallos = total - aciertos;
  const tasa = total ? Math.round((aciertos / total) * 100) : 0;
  $("int-kpis").innerHTML = `<div class="kpis">
    <div class="kpi"><div class="k-label">Intentos</div><div class="k-value">${num(total)}</div><div class="k-note">en el historial</div></div>
    <div class="kpi"><div class="k-label">Aciertos</div><div class="k-value">${num(aciertos)}</div><div class="k-note pos">${tasa}% del total</div></div>
    <div class="kpi"><div class="k-label">Fallos</div><div class="k-value">${num(fallos)}</div><div class="k-note">${fallos ? "generan repasos" : "sin fallos"}</div></div>
    <div class="kpi"><div class="k-label">Tasa de acierto</div><div class="k-value">${tasa}<span class="k-unit">%</span></div><div class="k-note">aciertos / intentos</div></div>
  </div>`;

  $("int-filtros").innerHTML = [["todos", "Todos", total], ["acierto", "Aciertos", aciertos], ["fallo", "Fallos", fallos]]
    .map(([k, label, n]) => `<button class="chip ${S.intFilter === k ? "active" : ""}" data-int-filter="${k}">${label}<span class="n">${n}</span></button>`).join("");

  const q = S.intQ.toLowerCase();
  const filas = S.intentos
    .filter((i) => (S.intFilter === "todos" || i.veredicto === S.intFilter)
      && (!q || i.problema.toLowerCase().includes(q) || i.motivos.join(" ").toLowerCase().includes(q)))
    .sort((a, b) => b.fecha.localeCompare(a.fecha));

  if (!filas.length) {
    $("int-body").innerHTML = `<div class="empty"><span class="title">Sin intentos que mostrar</span><p>Cambia el filtro o revisa el historial.</p></div>`;
    return;
  }
  $("int-body").innerHTML = `<div class="card flush"><div class="table-wrap"><table class="table">
    <thead><tr><th>Fecha</th><th>Problema</th><th>Veredicto</th><th>Motivos</th></tr></thead>
    <tbody>${filas.map((i) => `<tr>
      <td class="mono" style="font-size:11px;color:var(--muted)">${esc(i.fecha)}</td>
      <td>${problemLink(i.problema, i.problema)}</td>
      <td><span class="badge ${i.veredicto === "acierto" ? "acierto" : "fallo"}"><span class="dot"></span>${esc(i.veredicto)}</span></td>
      <td class="muted">${i.motivos.length ? esc(i.motivos.join(", ")) : "—"}</td>
    </tr>`).join("")}</tbody>
  </table></div></div>${rawDetails(S.intentosRun)}`;

  $("int-filtros").querySelectorAll("[data-int-filter]").forEach((b) => b.onclick = () => {
    S.intFilter = b.dataset.intFilter;
    renderIntentos();
  });
}

/* ---------------- CANDIDATOS ---------------- */

function ensureCandidatos(force = false) {
  if (S.busy.cand) return;
  if (!force && S.loaded.candidatos) { renderCandidatos(); return; }
  const nivel = $("cand-nivel").value.trim();
  if (!nivel) { $("cand-body").innerHTML = `<div class="notice warn"><svg><use href="#i-alert"/></svg><div>Indica un nivel para buscar candidatos.</div></div>`; return; }
  loadCandidatos(force);
}

async function loadCandidatos(force) {
  S.busy.cand = true;
  busyBtn($("cand-go"), true, "Buscando…");
  if (S.screen === "candidatos") $("cand-body").innerHTML = loadingHtml("Filtrando candidatos por nivel y prerrequisitos…");
  try {
    const d = await api("/api/run", {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ subcommand: "candidatos", options: {
        nivel: $("cand-nivel").value.trim(),
        catalogo: S.rutas.catalogo, prerrequisitos: S.rutas.prerrequisitos,
        historial: S.rutas.historial, resueltos: S.rutas.resueltos,
        parametros: S.rutas.parametros
      } })
    });
    S.candRun = d;
    S.candidatos = parseCandidatos(d.stdout);
    S.candTotal = parseCandidatosTotal(d.stdout);
    S.loaded.candidatos = d.exit_code === 0;
    if (d.exit_code !== 0) {
      if (S.screen === "candidatos") $("cand-body").innerHTML = cliError(d, "No se pudieron calcular candidatos") + rawDetails(d);
      return;
    }
    if (S.screen === "candidatos") renderCandidatos();
  } catch (e) {
    if (S.screen === "candidatos") $("cand-body").innerHTML = `<div class="notice error"><svg><use href="#i-alert"/></svg><div>${esc(e.message)}</div></div>`;
  } finally {
    S.busy.cand = false;
    busyBtn($("cand-go"), false);
  }
}

function parseCandidatos(stdout) {
  const out = [];
  for (const l of String(stdout || "").split("\n")) {
    const m = l.match(/^candidato:\s*(\S+)\s*\|\s*rating:\s*(\S+)\s*\|\s*l[íi]mite:\s*(\S+)\s*\|\s*temas:\s*(.*)$/);
    if (m) out.push({ problema: m[1], rating: Number(m[2]), limite: m[3], temas: m[4] });
  }
  return out;
}
function parseCandidatosTotal(stdout) {
  const t = String(stdout || "").match(/^total:\s*(\d+)/m);
  const ms = String(stdout || "").match(/^milisegundos:\s*(\d+)/m);
  return { total: t ? Number(t[1]) : null, ms: ms ? Number(ms[1]) : null };
}

function renderCandidatos() {
  const nivel = Number($("cand-nivel").value) || 0;
  $("cand-band").textContent = `alrededor de ${nivel} · banda 100–200`;
  $("cand-total").innerHTML = S.candTotal && S.candTotal.total != null
    ? `<span>${S.candTotal.total} candidatos</span><span>· ${fmtMs(S.candTotal.ms)}</span>` : "";
  $("cand-presets").querySelectorAll("button").forEach((b) => b.classList.toggle("active", Number(b.dataset.nivel) === nivel));

  if (!S.candidatos.length) {
    $("cand-body").innerHTML = `<div class="empty"><span class="title">Ningún candidato con ese nivel</span><p>Prueba otro nivel o revisa los prerrequisitos y el historial.</p></div>`;
    return;
  }
  $("cand-body").innerHTML = `<div class="card flush" style="margin-bottom:16px"><div class="table-wrap"><table class="table">
    <thead><tr><th>Problema</th><th class="num">Rating</th><th class="num">Límite</th><th>Temas</th></tr></thead>
    <tbody>${S.candidatos.map((c) => `<tr>
      <td><a href="${esc(problemUrl(c.problema) || "#")}" target="_blank" rel="noopener" class="mono" style="font-size:11.5px">${esc(c.problema)}</a></td>
      <td class="num">${esc(c.rating)}</td>
      <td class="num">${esc(c.limite)} min</td>
      <td>${c.temas && c.temas !== "(sin_tema)" ? `<span class="tag">${esc(c.temas)}</span>` : `<span class="faint">sin tema</span>`}</td>
    </tr>`).join("")}</tbody>
  </table></div></div>${rawDetails(S.candRun)}`;
}

/* ---------------- CATÁLOGO ---------------- */

function ensureCatalogo(force = false) {
  if (S.busy.cat) return;
  if (!S.files.catalogo || !S.files.catalogo.existe) {
    $("cat-summary").innerHTML = `<div class="empty"><svg><use href="#i-book"/></svg><span class="title">No hay catálogo</span><p>Sube el JSON de <code>problemset.problems</code> en Datos para consultar problemas.</p><div class="row"><button class="btn" data-goto="datos">Ir a Datos</button></div></div>`;
    return;
  }
  if (!force && S.loaded.catalogo) { renderCatalogo(); return; }
  loadCatalogo(force);
}

async function loadCatalogo(force) {
  S.busy.cat = true;
  if (S.screen === "catalogo") $("cat-summary").innerHTML = loadingHtml("Leyendo el catálogo…");
  try {
    const d = await api("/api/run", {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ subcommand: "catalogo", options: {
        catalogo: S.rutas.catalogo, parametros: S.rutas.parametros
      } })
    });
    S.catRun = d;
    S.catalogo = parseKV(d.stdout);
    S.loaded.catalogo = d.exit_code === 0;
    if (d.exit_code !== 0) {
      if (S.screen === "catalogo") $("cat-summary").innerHTML = cliError(d, "No se pudo leer el catálogo") + rawDetails(d);
      return;
    }
    if (S.screen === "catalogo") renderCatalogo();
  } catch (e) {
    if (S.screen === "catalogo") $("cat-summary").innerHTML = `<div class="notice error"><svg><use href="#i-alert"/></svg><div>${esc(e.message)}</div></div>`;
  } finally {
    S.busy.cat = false;
  }
}

function parseKV(stdout) {
  const kv = {};
  for (const l of String(stdout || "").split("\n")) {
    const m = l.match(/^([^:]+):\s*(.*)$/);
    if (m) kv[m[1].trim().toLowerCase()] = m[2].trim();
  }
  return kv;
}

function renderCatalogo() {
  const c = S.catalogo || {};
  const con = c["problemas con rating"];
  const sin = c["excluidos sin rating"];
  const min = c["rating min"];
  const max = c["rating max"];
  $("cat-lede").innerHTML = `${con ? `<strong>${esc(con)}</strong> problemas con rating` : "Metadatos del catálogo"} · ${esc(S.rutas.catalogo)}.`;
  $("cat-summary").innerHTML = `<div class="kpis">
    <div class="kpi"><div class="k-label">Problemas con rating</div><div class="k-value">${esc(con ?? "—")}</div><div class="k-note">disponibles para el plan</div></div>
    <div class="kpi"><div class="k-label">Excluidos sin rating</div><div class="k-value">${esc(sin ?? "—")}</div><div class="k-note">no entran al plan</div></div>
    <div class="kpi"><div class="k-label">Rating mínimo</div><div class="k-value">${esc(min ?? "—")}</div><div class="k-note">del catálogo</div></div>
    <div class="kpi"><div class="k-label">Rating máximo</div><div class="k-value">${esc(max ?? "—")}</div><div class="k-note">del catálogo</div></div>
  </div>`;
}

async function lookupProblem() {
  const id = $("cat-problema").value.trim();
  if (!id) { ensureCatalogo(true); $("cat-detail").innerHTML = ""; return; }
  const btn = $("cat-form").querySelector("button");
  busyBtn(btn, true, "Consultando…");
  $("cat-detail").innerHTML = loadingHtml("Buscando el problema…");
  try {
    const d = await api("/api/run", {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ subcommand: "catalogo", options: {
        catalogo: S.rutas.catalogo, problema: id, parametros: S.rutas.parametros
      } })
    });
    if (d.exit_code !== 0) {
      $("cat-detail").innerHTML = cliError(d, `No se encontró ${id}`) + rawDetails(d);
      return;
    }
    const kv = parseKV(d.stdout);
    const tags = (kv.tags || "").replace(/^\[|\]$/g, "").split(",").map((t) => t.trim()).filter(Boolean);
    const url = /^https?:\/\//.test(kv.enlace || "") ? kv.enlace : (problemUrl(id) || "");
    $("cat-detail").innerHTML = `<div class="card">
      <div class="problem">
        <div class="problem-head">
          <div style="flex:1">
            <div class="problem-id">${esc(id)}</div>
            <div class="problem-name">${esc(kv.nombre || id)}</div>
          </div>
          ${url ? `<a class="btn sm" href="${esc(url)}" target="_blank" rel="noopener">Codeforces ${externalIcon()}</a>` : ""}
        </div>
        <div class="facts">
          <div class="fact"><div class="k">Rating</div><div class="v">${esc(kv.rating ?? "—")}</div></div>
          <div class="fact"><div class="k">Límite</div><div class="v">${esc(kv.limite ?? "—")} <span class="k-unit">min</span></div></div>
          <div class="fact"><div class="k">Temas</div><div class="v" style="font-size:12px">${tags.length ? tags.map((t) => `<span class="tag">${esc(t)}</span>`).join(" ") : "—"}</div></div>
        </div>
        ${rawDetails(d)}
      </div>
    </div>`;
  } catch (e) {
    $("cat-detail").innerHTML = `<div class="notice error"><svg><use href="#i-alert"/></svg><div>${esc(e.message)}</div></div>`;
  } finally {
    busyBtn(btn, false);
  }
}

/* ---------------- PARÁMETROS ---------------- */

function parseParametros() {
  const text = (S.files.parametros && S.files.parametros.contenido) || "";
  const rows = [];
  for (const linea of text.split("\n")) {
    const t = linea.split("%")[0].trim();
    const m = t.match(/^([a-z_]+)\((.*)\)\.?\s*$/i);
    if (!m) continue;
    const args = m[2].split(",").map((x) => x.trim().replace(/^"|"$/g, ""));
    rows.push({ key: m[1], args });
  }
  return rows;
}

function renderParametros() {
  const rows = parseParametros();
  const cont = $("params-body");
  if (!rows.length) {
    cont.innerHTML = `<div class="empty"><svg><use href="#i-sliders"/></svg><span class="title">No se pudo leer parametros.pl</span><p>Revisa la ruta en Archivos de trabajo.</p><div class="row"><button class="btn" data-open-files>Cambiar ruta</button></div></div>`;
    return;
  }
  const limites = rows.filter((r) => r.key === "limite_tiempo");
  const ignorados = rows.filter((r) => r.key === "temas_ignorados").map((r) => r.args[0]);
  const simple = rows.filter((r) => r.key !== "limite_tiempo" && r.key !== "temas_ignorados");
  const general = simple.filter((r) => !/^(simulacro|verificacion|repaso)_/.test(r.key));
  const eventos = simple.filter((r) => /^(simulacro|verificacion|repaso)_/.test(r.key));

  const filaSimple = (r) => {
    const val = r.args.map((a) => a === "inf" ? "∞" : a).join(", ");
    return `<tr><td>${esc(r.key)}</td><td class="desc">${esc(PARAM_DESC[r.key] || "")}</td><td class="val">${esc(val)}</td></tr>`;
  };

  cont.innerHTML = `<div class="grid">
    <div class="col-6 stack">
      <div class="card">
        <div class="card-head"><h2>Límite de tiempo por rating</h2><span class="sub">limite_tiempo/3</span></div>
        <div class="table-wrap"><table class="table params-table">
          <thead><tr><th>Rango</th><th>Minutos</th></tr></thead>
          <tbody>${limites.map((r) => {
            const [a, b, min] = r.args;
            const rango = `${esc(a)} – ${b === "inf" ? "∞" : esc(b)}`;
            return `<tr><td>${rango}</td><td class="num">${esc(min)} min</td></tr>`;
          }).join("")}</tbody>
        </table></div>
      </div>
      <div class="card">
        <div class="card-head"><h2>Selección, nivel y plan</h2></div>
        <div class="table-wrap"><table class="table params-table"><tbody>${general.map(filaSimple).join("")}</tbody></table></div>
      </div>
    </div>
    <div class="col-6 stack">
      <div class="card">
        <div class="card-head"><h2>Repasos y eventos</h2></div>
        <div class="table-wrap"><table class="table params-table"><tbody>${eventos.map(filaSimple).join("")}</tbody></table></div>
      </div>
      <div class="card">
        <div class="card-head"><h2>Etiquetas ignoradas</h2><span class="sub">no generan estado de tema</span></div>
        <div class="tags">${ignorados.length ? ignorados.map((t) => `<span class="tag">${esc(t)}</span>`).join(" ") : "<span class='faint'>—</span>"}</div>
      </div>
      <div class="notice info"><svg><use href="#i-info"/></svg><div>Los parámetros son parte del núcleo Prolog. Para cambiarlos, edita <code>config/parametros.pl</code> en Datos y vuelve a ejecutar.</div></div>
    </div>
  </div>`;
}

/* ---------------- DATOS ---------------- */

function updateEditorReadOnly() {
  const esParam = S.editorFile === "parametros";
  $("editor-readonly").classList.toggle("hidden", !esParam);
  $("editor-save").disabled = esParam || !S.editorDirty;
  $("editor-save").textContent = esParam ? "Solo lectura" : "Guardar";
}

function renderEditorTabs() {
  const tabs = $("editor-tabs");
  tabs.innerHTML = EDITOR_FILES.map((k) => {
    const f = FILE_DEFS.find((x) => x.key === k);
    return `<button type="button" data-editor="${k}" class="${S.editorFile === k ? "active" : ""}">${esc(f.label)}</button>`;
  }).join("");
  tabs.querySelectorAll("[data-editor]").forEach((b) => b.onclick = () => {
    if (S.editorDirty && !confirm("Hay cambios sin guardar. ¿Cambiar de archivo igualmente?")) return;
    S.editorFile = b.dataset.editor;
    S.editorDirty = false;
    renderEditorTabs();
    loadEditorContent();
  });
}

function loadEditorContent() {
  const key = S.editorFile;
  const st = S.files[key] || {};
  const contenido = st.contenido || "";
  $("editor").value = contenido;
  $("editor-sub").textContent = key === "parametros" ? S.rutas.parametros : S.rutas[key] || DATA_NAMES[key];
  $("editor").readOnly = key === "parametros";
  $("editor-note").textContent = st.existe ? "" : "el archivo no existe todavía";
  S.editorDirty = false;
  $("editor-dirty").innerHTML = "";
  updateEditorCounters();
  updateEditorReadOnly();
}

function updateEditorCounters() {
  const txt = $("editor").value;
  const lineas = txt ? txt.split("\n").length : 0;
  $("editor-lines").textContent = `${num(lineas)} líneas`;
  $("editor-bytes").textContent = fmtBytes(new Blob([txt]).size);
  $("editor-dirty").innerHTML = S.editorDirty ? `<span class="badge repaso"><span class="dot"></span>sin guardar</span>` : "";
}

async function saveEditor() {
  if (S.editorFile === "parametros") return;
  const key = S.editorFile;
  const contenido = $("editor").value;
  try {
    const d = await api("/api/data", {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ nombre: DATA_NAMES[key], ruta: S.rutas[key], contenido })
    });
    S.files[key] = { existe: true, contenido, bytes: d.bytes || contenido.length };
    S.editorDirty = false;
    updateEditorCounters();
    updateEditorReadOnly();
    renderDatosFiles();
    toast("Guardado", `${S.rutas[key]} · ${fmtBytes(d.bytes)}`, "ok");
    if (key === "prerrequisitos" || key === "historial") {
      S.loaded.temas = false; S.loaded.intentos = false;
    }
    if (key === "historial" || key === "disponibilidad" || key === "prerrequisitos") {
      S.loaded.candidatos = false;
    }
  } catch (e) {
    toast("No se pudo guardar", e.message, "error");
  }
}

function renderDatosFiles() {
  const caja = $("datos-files");
  if (!caja) return;
  const etiqueta = $("cat-path-label");
  if (etiqueta) etiqueta.textContent = S.rutas.catalogo || "datos/catalogo.json";
  const filas = FILE_DEFS.map((f) => {
    const st = S.files[f.key] || {};
    const ok = !!st.existe;
    return `<div class="file-row">
      <svg><use href="#i-file"/></svg>
      <div><div class="file-name">${esc(f.label)}</div><div class="file-path" title="${esc(S.rutas[f.key] || "—")}">${esc((S.rutas[f.key] || "—").split("/").pop())}</div></div>
      <div class="file-state"><span class="dot ${ok ? "ok" : "bad"}"></span>${ok ? fmtBytes(st.bytes || (st.contenido || "").length) : "falta"}</div>
    </div>`;
  }).join("");
  caja.innerHTML = filas;
}

async function renderFixtures() {
  const caja = $("fixtures");
  if (!caja) return;
  try {
    const d = await api("/api/fixtures");
    S.fixtures = d.fixtures || [];
  } catch (e) { S.fixtures = []; }
  caja.innerHTML = S.fixtures.map((f) => {
    const destino = fixtureDestino(f.nombre);
    return `<div class="row" style="gap:8px">
      <span class="mono small" style="flex:1;min-width:0;overflow-wrap:anywhere">${esc(f.nombre)}</span>
      <span class="small faint">${fmtBytes(f.bytes)}</span>
      ${destino ? `<button class="btn sm" data-fixture="${esc(f.nombre)}" data-destino="${esc(destino)}">Usar</button>` : ""}
    </div>`;
  }).join("");
  caja.querySelectorAll("[data-fixture]").forEach((b) => b.onclick = () => usarFixture(b.dataset.fixture, b.dataset.destino, b));
}

function fixtureDestino(nombre) {
  if (nombre.startsWith("catalogo")) return "datos/catalogo_demo.json";
  if (nombre.includes("prerrequisitos")) return "datos/prerrequisitos_demo.csv";
  if (nombre.includes("historial")) return "datos/historial_demo.csv";
  if (nombre.includes("disponibilidad")) return "datos/disponibilidad_demo.csv";
  if (nombre.includes("verificaciones")) return "datos/verificaciones.csv";
  if (nombre.startsWith("resueltos")) return "datos/resueltos_demo.txt";
  return null;
}

async function usarFixture(nombre, destino, btn) {
  busyBtn(btn, true, "…");
  try {
    await api("/api/fixture-usar", {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ fixture: nombre, destino })
    });
    toast("Fixture copiada", `${nombre} → ${destino}`, "ok");
    await afterDataChange();
  } catch (e) {
    toast("No se pudo copiar", e.message, "error");
    busyBtn(btn, false);
  }
}

async function afterDataChange() {
  await loadData();
  await refreshPlanes();
  await loadLatestPlan();
  renderDatosFiles();
  renderPlanFiles();
  renderOverview();
  syncOpcionales();
  if (S.screen === "datos") loadEditorContent();
}

async function loadDemo() {
  const botones = [$("demo-load"), $("demo-load-2")].filter(Boolean);
  botones.forEach((b) => busyBtn(b, true, "Cargando…"));
  const DEMO = [
    ["catalogo_plan.json", "datos/catalogo_demo.json"],
    ["prerrequisitos_plan.csv", "datos/prerrequisitos_demo.csv"],
    ["historial_plan.csv", "datos/historial_demo.csv"],
    ["disponibilidad_plan.csv", "datos/disponibilidad_demo.csv"]
  ];
  try {
    for (const [fixture, destino] of DEMO) {
      await api("/api/fixture-usar", {
        method: "POST", headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ fixture, destino })
      });
    }
    Object.assign(S.rutas, {
      catalogo: "datos/catalogo_demo.json",
      prerrequisitos: "datos/prerrequisitos_demo.csv",
      historial: "datos/historial_demo.csv",
      disponibilidad: "datos/disponibilidad_demo.csv"
    });
    saveRutas();
    renderDrawer();
    S.plan = null;
    S.planRun = null;
    S.repRun = null;
    await afterDataChange();
    $("plan-hoy").value = "2026-11-23";
    $("plan-dias").value = "14";
    $("rep-hoy").value = "2026-11-23";
    $("cat-problema").value = "";
    toast("Juego de prueba cargado", "Rutas apuntando a datos/*_demo.* · hoy 2026-11-23, 14 días.", "ok");
    go("plan");
  } catch (e) {
    toast("No se pudo cargar el juego de prueba", e.message, "error");
  } finally {
    botones.forEach((b) => busyBtn(b, false));
  }
}

function renderPlanAvailability() {
  const caja = $("plan-availability");
  if (!caja) return;
  const av = availability();
  const hoy = $("plan-hoy").value;
  if (!av.length) {
    caja.innerHTML = `<div class="notice"><svg><use href="#i-info"/></svg><div>Sin filas de disponibilidad legibles en <code>${esc(S.rutas.disponibilidad)}</code>.</div></div>`;
    $("plan-hoy-hint").textContent = "Debe existir en la disponibilidad.";
    return;
  }
  const total = av.reduce((a, d) => a + d.minutos, 0);
  const hay = av.some((d) => d.fecha === hoy);
  const rango = `${fmtDay(av[0].fecha, false)} → ${fmtDay(av[av.length - 1].fecha, false)}`;
  $("plan-hoy-hint").textContent = hay ? "Fecha disponible en el CSV." : "Ojo: esta fecha no está en el CSV.";
  caja.innerHTML = `<div class="notice ${hay ? "ok" : "warn"}" style="font-size:11.5px">
    <svg><use href="#i-${hay ? "check-circle" : "alert"}"/></svg>
    <div><b>${av.length} días con disponibilidad</b> · ${rango}<br>${num(total)} minutos declarados en total.</div>
  </div>`;
}

function renderDrawer() {
  const caja = $("drawer-files");
  if (!caja) return;
  caja.innerHTML = FILE_DEFS.map((f) => `
    <div class="field">
      <label for="ruta-${f.key}">${esc(f.label)}${f.req ? "" : ' <span class="opt">opcional</span>'}</label>
      <input class="input mono" id="ruta-${f.key}" data-ruta-key="${f.key}" value="${esc(S.rutas[f.key] || "")}" spellcheck="false">
      <span class="hint">${esc(f.desc)}</span>
    </div>`).join("");
}

function saveDrawer() {
  const nuevos = {};
  $$("#drawer-files [data-ruta-key]").forEach((inp) => {
    nuevos[inp.dataset.rutaKey] = inp.value.trim();
  });
  const faltan = FILE_DEFS.filter((f) => f.req && !nuevos[f.key]);
  if (faltan.length) {
    toast("Faltan rutas", faltan.map((f) => f.label).join(", "), "warn");
    return;
  }
  S.rutas = nuevos;
  saveRutas();
  closeDrawer();
  afterDataChange();
  S.loaded = { temas: false, intentos: false, candidatos: false, catalogo: false };
  toast("Rutas actualizadas", "Se aplican a todas las secciones.", "ok");
  if (S.screen !== "resumen") onEnter(S.screen);
}

/* ---------------- eventos ---------------- */

function initForms() {
  $("plan-hoy").value = todayISO();
  $("plan-dias").value = "14";
  $("rep-hoy").value = todayISO();
  $("plan-save").onchange = () => $("plan-save-row").classList.toggle("hidden", !$("plan-save").checked);
  $("rep-save").onchange = () => $("rep-salida").closest(".form-row").classList.toggle("hidden", !$("rep-save").checked);
  $("plan-hoy").addEventListener("change", renderPlanAvailability);
  renderPlanAvailability();
  renderEditorTabs();
  loadEditorContent();
  renderDatosFiles();
}

function bindEvents() {
  window.addEventListener("hashchange", route);

  document.addEventListener("click", (ev) => {
    const nav = ev.target.closest(".nav-item");
    if (nav) { go(nav.dataset.screen); return; }
    const goto = ev.target.closest("[data-goto]");
    if (goto) { go(goto.dataset.goto); return; }
    if (ev.target.closest("[data-open-files]")) { openDrawer(); return; }
    if (ev.target.closest("[data-demo]")) { loadDemo(); return; }
    if (ev.target.closest("[data-submit-plan]")) { runPlan(); return; }
    if (ev.target.closest("[data-goto-datos]")) { go("datos"); setTimeout(() => $("editor").focus(), 50); return; }
  });

  $("plan-form").addEventListener("submit", (e) => { e.preventDefault(); runPlan(); });
  $("rep-form").addEventListener("submit", (e) => { e.preventDefault(); runReplan(); });
  $("plan-go").onclick = () => runPlan();
  $("rep-go").onclick = () => runReplan();
  $("plan-load-btn").onclick = () => {
    S.showPlans = !S.showPlans;
    if (S.showPlans) renderPlanList(); else renderPlanEmptyOrSaved();
  };

  $("rep-vigente").onchange = () => {
    $("rep-vigente-manual").value = $("rep-vigente").value;
    renderRepEmpty();
  };

  $("temas-refresh").onclick = () => loadTemas(true);
  $("int-refresh").onclick = () => loadIntentos(true);
  $("cand-refresh").onclick = () => loadCandidatos(true);
  $("cat-refresh").onclick = () => loadCatalogo(true);

  $("temas-q").addEventListener("input", (e) => { S.temasQ = e.target.value; renderTemas(); });
  $("temas-solo-trabajables").addEventListener("change", (e) => { S.temasSolo = e.target.checked; renderTemas(); });
  $("int-q").addEventListener("input", (e) => { S.intQ = e.target.value; renderIntentos(); });

  $("cand-go").onclick = () => loadCandidatos(true);
  $("cand-nivel").addEventListener("change", () => loadCandidatos(true));
  $("cand-presets").querySelectorAll("button").forEach((b) => b.onclick = () => {
    $("cand-nivel").value = b.dataset.nivel;
    loadCandidatos(true);
  });

  $("cat-form").addEventListener("submit", (e) => { e.preventDefault(); lookupProblem(); });

  // Editor
  $("editor").addEventListener("input", () => {
    S.editorDirty = true;
    updateEditorCounters();
    updateEditorReadOnly();
  });
  $("editor-save").onclick = saveEditor;
  $("editor-reload").onclick = () => {
    if (S.editorDirty && !confirm("Se perderán los cambios sin guardar. ¿Recargar?")) return;
    loadEditorContent();
    toast("Archivo recargado", S.rutas[S.editorFile] || "", "ok");
  };

  // Catálogo: archivo
  $("cat-file-btn").onclick = () => $("cat-file").click();
  $("cat-file").addEventListener("change", (e) => {
    const f = e.target.files[0];
    if (f) readCatalogFile(f);
  });
  const drop = $("cat-drop");
  ["dragenter", "dragover"].forEach((n) => drop.addEventListener(n, (e) => { e.preventDefault(); drop.classList.add("hover"); }));
  ["dragleave", "drop"].forEach((n) => drop.addEventListener(n, (e) => { e.preventDefault(); drop.classList.remove("hover"); }));
  drop.addEventListener("drop", (e) => {
    const f = e.dataTransfer.files[0];
    if (f) readCatalogFile(f);
  });
  $("cat-paste-save").onclick = () => saveCatalogo($("cat-paste").value, $("cat-paste-save"));

  // Demo
  $("demo-load").onclick = loadDemo;
  $("demo-load-2").onclick = loadDemo;

  // Drawer
  $("drawer-close").onclick = closeDrawer;
  $("drawer-overlay").onclick = closeDrawer;
  $("drawer-save").onclick = saveDrawer;
  $("drawer-reset").onclick = () => {
    S.rutas = Object.assign({}, S.defaults.rutas);
    renderDrawer();
    toast("Rutas restablecidas", "Pulsa Guardar rutas para aplicarlas.", "ok");
  };
  document.addEventListener("keydown", (e) => {
    if (e.key === "Escape") closeDrawer();
  });
}

function openDrawer() {
  renderDrawer();
  $("drawer").classList.add("open");
  $("drawer").setAttribute("aria-hidden", "false");
  $("drawer-overlay").classList.add("open");
  setTimeout(() => { const f = $("ruta-catalogo"); if (f) f.focus(); }, 80);
}
function closeDrawer() {
  $("drawer").classList.remove("open");
  $("drawer").setAttribute("aria-hidden", "true");
  $("drawer-overlay").classList.remove("open");
}

function readCatalogFile(file) {
  $("cat-upload-name").textContent = `${file.name} · ${fmtBytes(file.size)}`;
  const reader = new FileReader();
  reader.onload = () => {
    $("cat-paste").value = String(reader.result || "");
    saveCatalogo(String(reader.result || ""), $("cat-file-btn"));
  };
  reader.onerror = () => toast("No se pudo leer el archivo", file.name, "error");
  reader.readAsText(file);
}

async function saveCatalogo(contenido, btn) {
  if (!contenido || !contenido.trim()) { toast("Catálogo vacío", "Pega el JSON o elige un archivo.", "warn"); return; }
  busyBtn(btn, true, "Guardando…");
  try {
    await api("/api/catalogo", {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ contenido, ruta: S.rutas.catalogo })
    });
    await checkCatalogo();
    S.loaded.catalogo = false;
    renderDatosFiles();
    renderOverview();
    toast("Catálogo guardado", `${S.rutas.catalogo} · listo para el plan.`, "ok");
  } catch (e) {
    toast("No se pudo guardar el catálogo", e.message, "error");
  } finally {
    busyBtn(btn, false);
  }
}

function bindDynamic(cont) {
  cont.querySelectorAll("[data-goto]").forEach((b) => b.onclick = () => go(b.dataset.goto));
  cont.querySelectorAll("[data-demo]").forEach((b) => b.onclick = loadDemo);
  cont.querySelectorAll("[data-open-files]").forEach((b) => b.onclick = openDrawer);
}

boot();
