/* CPTrainPlan GUI — capa de presentación sobre la CLI.
 * No contiene lógica de negocio: cada acción lanza un subcomando de
 * `swipl src/main.pl` a través de /api/run y pinta lo que la CLI devuelve.
 */
"use strict";

const RUTAS = {};           // nombre lógico -> ruta por defecto de la CLI
const OPCIONES = {};        // subcomando -> banderas válidas
const $ = (id) => document.getElementById(id);
const ESC_MAP = { "&": "amp", "<": "lt", ">": "gt", '"': "quot", "'": "#39" };
const esc = (s) => String(s ?? "").replace(/[&<>"']/g,
  (c) => String.fromCharCode(38) + ESC_MAP[c] + String.fromCharCode(59));

/* ---------- arranque ---------- */

async function arrancar() {
  try {
    const r = await fetch("/api/defaults");
    const d = await r.json();
    Object.assign(RUTAS, d.rutas);
    Object.assign(OPCIONES, d.opciones);
    $("punto-cli").className = "punto ok";
    $("texto-cli").textContent = "CLI lista (swipl)";
  } catch (e) {
    $("punto-cli").className = "punto bad";
    $("texto-cli").textContent = "sin servidor: " + e.message;
    return;
  }
  pintarRutasComunes();
  document.querySelectorAll("input[data-ruta]").forEach((inp) => {
    inp.value = RUTAS[inp.dataset.ruta] || "";
    inp.addEventListener("change", sincronizarRuta);
  });
  $("plan-hoy").value = fechaHoyISO();
  cargarEditor();
  cargarFixtures();
}

function fechaHoyISO() {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
}

/* Una sola fuente de verdad para cada ruta: cambiarla arriba se propaga. */
function sincronizarRuta(ev) {
  const nombre = ev.target.dataset.ruta;
  document.querySelectorAll(`input[data-ruta="${nombre}"]`).forEach((inp) => {
    if (inp !== ev.target) inp.value = ev.target.value;
  });
}

function pintarRutasComunes() {
  const caja = $("rutas-comunes");
  caja.innerHTML = "";
  const etiquetas = {
    catalogo: "Catálogo (JSON)",
    prerrequisitos: "Prerrequisitos",
    historial: "Historial",
    resueltos: "Resueltos",
    disponibilidad: "Disponibilidad",
    parametros: "Parámetros",
  };
  for (const [nombre, ruta] of Object.entries(RUTAS)) {
    const div = document.createElement("div");
    div.className = "campo";
    div.innerHTML = `<label>${esc(etiquetas[nombre] || nombre)}</label>
      <input type="text" data-ruta="${esc(nombre)}" value="${esc(ruta)}">`;
    caja.appendChild(div);
  }
  caja.querySelectorAll("input[data-ruta]").forEach((inp) =>
    inp.addEventListener("change", sincronizarRuta));
}

/* ---------- pestañas ---------- */

document.getElementById("tabs").addEventListener("click", (ev) => {
  const btn = ev.target.closest("button[data-tab]");
  if (!btn) return;
  document.querySelectorAll("nav.tabs button").forEach((b) => b.classList.remove("activa"));
  btn.classList.add("activa");
  document.querySelectorAll(".tab-panel").forEach((p) => p.classList.add("oculto"));
  $("panel-" + btn.dataset.tab).classList.remove("oculto");
});

/* ---------- ejecución de la CLI ---------- */

async function ejecutar(subcomando, opciones, destino) {
  destino = destino || $("out-" + subcomando);
  const boton = $("btn-" + subcomando);
  boton.disabled = true;
  boton.textContent = "Ejecutando…";
  destino.innerHTML = `<div class="aviso info">Lanzando <code>${esc(subcomando)}</code>… (puede tardar unos segundos)</div>`;
  try {
    const r = await fetch("/api/run", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ subcommand: subcomando, options: opciones }),
    });
    const d = await r.json();
    if (!r.ok) throw new Error(d.error || "error del servidor");
    pintarResultado(subcomando, d, destino);
    return d;
  } catch (e) {
    destino.innerHTML = `<div class="aviso error"><b>No se pudo ejecutar:</b> ${esc(e.message)}</div>`;
    return null;
  } finally {
    boton.disabled = false;
    boton.textContent = "Ejecutar";
  }
}

function pintarResultado(sub, d, destino) {
  const partes = [];
  const ok = d.exit_code === 0;
  const meta = `<div class="meta-ejecucion">exit=${d.exit_code} · ${d.ms} ms · ${esc(d.argv.join(" "))}</div>`;
  partes.push(meta);
  if (!ok) {
    const err = (d.stderr || "").trim() || "(sin mensaje de error)";
    partes.push(`<div class="aviso error"><b>La CLI terminó con código ${d.exit_code}:</b><br>${esc(err)}</div>`);
  }
  if (ok || d.stdout) {
    if (sub === "catalogo") partes.push(renderCatalogo(d));
    if (sub === "intentos") partes.push(renderIntentos(d));
    if (sub === "temas") partes.push(renderTemas(d));
    if (sub === "candidatos") partes.push(renderCandidatos(d));
    if (sub === "plan" || sub === "replanificar") partes.push(renderPlan(d));
  }
  // Avisos destacados: del campo JSON `avisos` y de las líneas 'aviso: ...' de
  // stderr (la CLI las emite con código 0, por eso se pintan aunque ok).
  partes.push(renderAvisos(d));
  destino.innerHTML = partes.join("");

  const esPlanConSalida = (sub === "plan" || sub === "replanificar") && ok && d.salida_contenido;
  const btnDesc = sub === "plan" ? $("btn-plan-descargar") : $("btn-replanificar-descargar");
  const nombreInp = sub === "plan" ? $("plan-salida-nombre") : $("rep-salida-nombre");
  if (esPlanConSalida && btnDesc) {
    btnDesc.classList.remove("oculto");
    btnDesc.onclick = () => descargar(d.salida_contenido, (nombreInp && nombreInp.value) || "plan.json");
  } else if (btnDesc) {
    btnDesc.classList.add("oculto");
  }
}

/* Avisos destacados: del campo JSON `avisos` del plan y de las líneas
   'aviso: ...' que la CLI escribe en stderr con código de salida 0. */
function renderAvisos(d) {
  const avisos = [];
  if (d.salida_contenido) {
    try {
      const plan = JSON.parse(d.salida_contenido);
      if (Array.isArray(plan.avisos)) {
        for (const a of plan.avisos) {
          if (a && String(a).trim()) avisos.push(String(a));
        }
      }
    } catch (e) { /* se ignora si no es JSON */ }
  }
  if (d.stderr) {
    for (const l of (d.stderr || "").split("\n")) {
      const t = l.trim();
      if (t.toLowerCase().startsWith("aviso:")) {
        avisos.push(t.replace(/^aviso:\s*/i, ""));
      }
    }
  }
  if (!avisos.length) return "";
  const items = avisos.map((a) => `<li>${esc(a)}</li>`).join("");
  return `<div class="aviso warn"><b>Avisos del plan:</b><ul style="margin:4px 0 0;padding-left:18px">${items}</ul></div>`;
}

function descargar(texto, nombre) {
  const blob = new Blob([texto], { type: "application/json" });
  const a = document.createElement("a");
  a.href = URL.createObjectURL(blob);
  a.download = nombre;
  a.click();
  URL.revokeObjectURL(a.href);
}

function salidaCruda(texto) {
  return `<details style="margin-top:10px"><summary style="cursor:pointer;font-size:13px;color:var(--ink-soft)">Ver salida cruda de la CLI</summary><pre class="salida-cruda">${esc(texto)}</pre></details>`;
}

/* ---------- render por subcomando ---------- */

function renderCatalogo(d) {
  const lineas = (d.stdout || "").trim().split("\n").filter(Boolean);
  const kv = {};
  for (const l of lineas) {
    const m = l.match(/^([a-z áéíóúñ]+): (.*)$/i);
    if (m) kv[m[1].trim().toLowerCase()] = m[2].trim();
  }
  if ("problemas con rating" in kv) {
    const claves = [["problemas con rating", "Problemas con rating"], ["excluidos sin rating", "Excluidos sin rating"],
      ["rating min", "Rating mínimo"], ["rating max", "Rating máximo"]];
    let html = '<div class="stats">';
    for (const [k, etq] of claves) {
      if (k in kv) html += stat(esc(kv[k]), etq);
    }
    return html + "</div>" + salidaCruda(d.stdout);
  }
  if (Object.keys(kv).length) {
    let html = "<table class='tabla'><tbody>";
    for (const [k, v] of Object.entries(kv)) html += `<tr><th>${esc(k)}</th><td>${esc(v)}</td></tr>`;
    return html + "</tbody></table>" + salidaCruda(d.stdout);
  }
  return salidaCruda(d.stdout || "(sin salida)");
}

function stat(v, k) {
  return `<div class="stat"><div class="k">${k}</div><div class="v">${v}</div></div>`;
}

function renderIntentos(d) {
  const filas = [];
  for (const l of (d.stdout || "").split("\n")) {
    const t = l.trim();
    if (!t) continue;
    const c = t.split(",").map((x) => x.trim());
    if (c.length < 3) continue;  // sin fecha/problema/veredicto: no pinta undefined
    filas.push(`<tr><td>${esc(c[0])}</td><td>${esc(c[1])}</td><td><span class="etiqueta ${esc(claseVeredicto(c[2]))}">${esc(c[2])}</span></td><td>${esc(c.slice(3).join(", "))}</td></tr>`);
  }
  if (!filas.length) return '<div class="vacio">El historial no tiene intentos que mostrar.</div>';
  return `<table class="tabla"><thead><tr><th>Fecha</th><th>Problema</th><th>Veredicto</th><th>Motivos</th></tr></thead><tbody>${filas.join("")}</tbody></table>` + salidaCruda(d.stdout);
}

function claseVeredicto(v) {
  if (v === "acierto") return "dominado";
  if (v === "fallo") return "debil";
  return "sin_datos";
}

function renderTemas(d) {
  const filas = [];
  for (const l of (d.stdout || "").split("\n")) {
    const m = l.match(/^tema:\s*(.+?)\s+estado:\s*(\S+)\s+intentos:\s*(\d+)\s+trabajable:\s*(\S+)/);
    if (!m) continue;
    const [, tema, estado, intentos, trab] = m;
    filas.push(`<tr><td>${esc(tema)}</td><td><span class="etiqueta ${esc(estado)}">${esc(estado)}</span></td><td>${esc(intentos)}</td><td><span class="etiqueta ${esc(trab)}">${esc(trab)}</span></td></tr>`);
  }
  if (!filas.length) return '<div class="vacio">Sin temas que mostrar.</div>';
  return `<table class="tabla"><thead><tr><th>Tema</th><th>Estado</th><th>Intentos</th><th>Trabajable</th></tr></thead><tbody>${filas.join("")}</tbody></table>` + salidaCruda(d.stdout);
}

function renderCandidatos(d) {
  const filas = [];
  let total = null, ms = null;
  for (const l of (d.stdout || "").split("\n")) {
    const mt = l.match(/^total:\s*(\d+)/); if (mt) { total = mt[1]; continue; }
    const mm = l.match(/^milisegundos:\s*(\d+)/); if (mm) { ms = mm[1]; continue; }
    const m = l.match(/^candidato:\s*(\S+)\s*\|\s*rating:\s*(\S+)\s*\|\s*límite:\s*(\S+)\s*\|\s*temas:\s*(.*)$/);
    if (m) filas.push(`<tr><td>${esc(m[1])}</td><td>${esc(m[2])}</td><td>${esc(m[3])} min</td><td>${esc(m[4])}</td></tr>`);
  }
  let head = "";
  if (total !== null) head = `<div class="stats">${stat(esc(total), "Candidatos")}${ms !== null ? stat(esc(ms), "Milisegundos") : ""}</div>`;
  if (!filas.length) return head + '<div class="vacio">Ningún candidato con esas restricciones.</div>';
  return head + `<table class="tabla"><thead><tr><th>Problema</th><th>Rating</th><th>Límite</th><th>Temas</th></tr></thead><tbody>${filas.join("")}</tbody></table>` + salidaCruda(d.stdout);
}

function renderPlan(d) {
  const partes = [];
  if (d.salida_contenido) {
    try {
      partes.push(renderPlanJson(JSON.parse(d.salida_contenido), d.salida_ruta));
    } catch (e) {
      partes.push(`<div class="aviso error">El JSON de salida no se pudo interpretar: ${esc(e.message)}</div>`);
    }
  }
  partes.push(renderPlanTexto(d.stdout || ""));
  return partes.join("");
}

/* Pinta el enlace solo si apunta a http(s); si no, texto plano escapado (sin href). */
function enlaceHtml(it) {
  const e = String(it.enlace ?? "");
  const valido = /^https?:\/\//.test(e);
  if (valido) return `<a href="${esc(e)}" target="_blank" rel="noopener">enlace ↗</a>`;
  return esc(e);
}

function renderPlanJson(plan, ruta) {
  const aviso = ruta ? `<div class="aviso ok">JSON guardado en <code>${esc(ruta)}</code> (nivel: ${esc(plan.nivel)}, hoy: ${esc(plan.hoy)}).</div>` : "";
  const dias = (plan.dias || []).map((dia) => {
    const pct = dia.disponible > 0 ? Math.min(100, Math.round((dia.carga / dia.disponible) * 100)) : 0;
    const items = (dia.items || []).map((it) => {
      const tags = (it.tags || []).map((t) => `<span class="etiqueta">${esc(t)}</span>`).join(" ");
      const tipo = esc(it.tipo || "");
      const estado = esc(it.estado || "");
      return `<li>
        <span class="titulo">${esc(it.problema)} · ${esc(it.nombre)} ${enlaceHtml(it)}</span>
        <span><span class="etiqueta tipo-${tipo}">${tipo}</span> <span class="etiqueta estado-${estado}">${estado}</span></span>
        <span class="datos">${esc(it.rating)} rating · ${esc(it.minutos)} min ${tags}</span>
        <span class="motivo">${esc(it.motivo)}</span>
      </li>`;
    }).join("");
    return `<div class="dia">
      <header><span class="n">Día ${esc(dia.dia)}</span><span class="f">${esc(dia.fecha)}</span>
        <span class="c">${esc(dia.carga)}/${esc(dia.disponible)} min${dia.disponible > 0 ? " · " + pct + "%" : ""}</span></header>
      <div class="barra"><i style="width:${pct}%"></i></div>
      <ul class="items">${items || '<li class="vacio">Sin problemas</li>'}</ul>
    </div>`;
  }).join("");
  return aviso + (dias || '<div class="vacio">El plan no tiene días.</div>');
}

function renderPlanTexto(texto) {
  /* Parseo de la salida humana de la CLI por si no se pidió JSON. */
  const dias = [];
  let actual = null, item = null;
  for (const linea of texto.split("\n")) {
    const md = linea.match(/^D[ií]a\s+(\d+)\s*\(([^)]+)\):\s*(\d+)\/(\d+)\s*minutos\s*$/);
    if (md) {
      actual = { dia: md[1], fecha: md[2], carga: md[3], disponible: md[4], items: [] };
      dias.push(actual); item = null; continue;
    }
    const mi = linea.match(/^ {2}(\S+)\s+(.*?)\s+(\d+)\s+(\d+)\s+(https?:\/\/\S+)\s*$/);
    if (mi && actual) {
      item = { problema: mi[1], nombre: mi[2], rating: mi[3], minutos: mi[4], enlace: mi[5], motivo: "" };
      actual.items.push(item); continue;
    }
    const mm = linea.match(/^ {4}(.+)$/);
    if (mm && item) item.motivo = mm[1];
  }
  if (!dias.length) return salidaCruda(texto);
  return dias.map((dia) => {
    const pct = Number(dia.disponible) > 0 ? Math.min(100, Math.round((Number(dia.carga) / Number(dia.disponible)) * 100)) : 0;
    const items = dia.items.map((it) => `<li>
      <span class="titulo">${esc(it.problema)} · ${esc(it.nombre)} ${enlaceHtml(it)}</span>
      <span></span>
      <span class="datos">${esc(it.rating)} rating · ${esc(it.minutos)} min</span>
      <span class="motivo">${esc(it.motivo)}</span></li>`).join("");
    return `<div class="dia">
      <header><span class="n">Día ${esc(dia.dia)}</span><span class="f">${esc(dia.fecha)}</span>
        <span class="c">${esc(dia.carga)}/${esc(dia.disponible)} min · ${pct}%</span></header>
      <div class="barra"><i style="width:${pct}%"></i></div>
      <ul class="items">${items || '<li class="vacio">Sin problemas</li>'}</ul></div>`;
  }).join("") + salidaCruda(texto);
}

/* ---------- pestaña Datos ---------- */

const DEMO = [
  ["catalogo_plan.json", "datos/catalogo_demo.json"],
  ["prerrequisitos_plan.csv", "datos/prerrequisitos_demo.csv"],
  ["historial_plan.csv", "datos/historial_demo.csv"],
  ["disponibilidad_plan.csv", "datos/disponibilidad_demo.csv"],
];

/* Cambia una ruta en todos los sitios a la vez (panel de rutas y pestañas). */
function setRuta(nombre, valor) {
  RUTAS[nombre] = valor;
  document.querySelectorAll(`input[data-ruta="${nombre}"]`).forEach((inp) => {
    inp.value = valor;
    inp.dispatchEvent(new Event("change"));
  });
}

async function cargarEditor() {
  const nombre = $("dato-nombre").value;
  const r = await fetch("/api/data", { headers: { "X-Archivo": nombre } });
  const d = await r.json();
  $("dato-contenido").value = d.contenido || "";
  $("btn-dato-guardar").disabled = nombre === "parametros.pl";
  $("btn-dato-guardar").textContent = nombre === "parametros.pl" ? "Solo lectura" : "Guardar";
}

async function guardarEditor() {
  const nombre = $("dato-nombre").value;
  const r = await fetch("/api/data", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ nombre, contenido: $("dato-contenido").value }),
  });
  const d = await r.json();
  if (!r.ok) return avisoEn($("dato-contenido"), "error", d.error);
  avisoEn($("dato-contenido"), "ok", `Guardado ${nombre} (${d.bytes} bytes).`);
}

function avisoEn(juntoA, tipo, texto) {
  const div = document.createElement("div");
  div.className = "aviso " + tipo;
  div.textContent = texto;
  juntoA.after(div);
  setTimeout(() => div.remove(), 6000);
}

async function cargarDemo() {
  for (const [fixture, destino] of DEMO) {
    const r = await fetch("/api/fixture-usar", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ fixture, destino }),
    });
    if (!r.ok) {
      const d = await r.json();
      return avisoEn($("btn-demo"), "error", `No se pudo copiar ${fixture}: ${d.error}`);
    }
  }
  setRuta("catalogo", "datos/catalogo_demo.json");
  setRuta("prerrequisitos", "datos/prerrequisitos_demo.csv");
  setRuta("historial", "datos/historial_demo.csv");
  setRuta("disponibilidad", "datos/disponibilidad_demo.csv");
  $("plan-hoy").value = "2026-11-23";
  $("plan-dias").value = "14";
  $("plan-nivel").value = "";
  await cargarEditor();
  avisoEn($("btn-demo"), "ok", "Juego de prueba cargado en datos/*_demo.* (no toca archivos versionados). Plan prefijado: hoy 2026-11-23, 14 días, nivel automático.");
}

async function subirCatalogo() {
  const contenido = $("catalogo-subir").value;
  const r = await fetch("/api/catalogo", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ contenido }),
  });
  const d = await r.json();
  avisoEn($("btn-catalogo-subir"), r.ok ? "ok" : "error",
    r.ok ? `Catálogo guardado en ${d.ruta}.` : d.error);
}

function destinoParaFixture(nombre) {
  if (nombre.startsWith("catalogo")) return "datos/catalogo_demo.json";
  if (nombre.includes("prerrequisitos")) return "datos/prerrequisitos_demo.csv";
  if (nombre.includes("historial")) return "datos/historial_demo.csv";
  if (nombre.includes("disponibilidad")) return "datos/disponibilidad_demo.csv";
  if (nombre.startsWith("resueltos")) return "datos/resueltos_demo.txt";
  return null;
}

async function cargarFixtures() {
  const r = await fetch("/api/fixtures");
  const d = await r.json();
  const caja = $("fixtures-lista");
  caja.innerHTML = "";
  for (const f of d.fixtures || []) {
    const destino = destinoParaFixture(f.nombre);
    const chip = document.createElement("span");
    chip.className = "etiqueta";
    chip.title = `${f.bytes} bytes`;
    chip.textContent = f.nombre;
    caja.appendChild(chip);
    if (destino) {
      const btn = document.createElement("button");
      btn.className = "btn suave";
      btn.style.fontSize = "12px";
      btn.style.padding = "4px 10px";
      btn.textContent = "usar → " + destino.replace("datos/", "");
      btn.onclick = async () => {
        const rr = await fetch("/api/fixture-usar", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ fixture: f.nombre, destino }),
        });
        const dd = await rr.json();
        avisoEn(btn, rr.ok ? "ok" : "error", rr.ok ? `${f.nombre} copiado a ${destino}` : dd.error);
      };
      caja.appendChild(btn);
    }
  }
}

/* ---------- cableado de botones ---------- */

$("btn-catalogo").onclick = () => ejecutar("catalogo", {
  catalogo: $("cat-catalogo").value,
  problema: $("cat-problema").value,
  parametros: $("cat-parametros").value,
});
$("btn-intentos").onclick = () => ejecutar("intentos", {
  catalogo: $("int-catalogo").value,
  historial: $("int-historial").value,
  parametros: $("int-parametros").value,
});
$("btn-temas").onclick = () => ejecutar("temas", {
  catalogo: $("tem-catalogo").value,
  prerrequisitos: $("tem-prerrequisitos").value,
  historial: $("tem-historial").value,
  parametros: $("tem-parametros").value,
});
$("btn-candidatos").onclick = () => ejecutar("candidatos", {
  nivel: $("cand-nivel").value,
  catalogo: $("cand-catalogo").value,
  prerrequisitos: $("cand-prerrequisitos").value,
  historial: $("cand-historial").value,
  resueltos: $("cand-resueltos").value,
  parametros: $("cand-parametros").value,
});
$("btn-plan").onclick = () => {
  const ops = {
    hoy: $("plan-hoy").value.trim(),
    nivel: $("plan-nivel").value,
    dias: $("plan-dias").value,
    catalogo: $("plan-catalogo").value,
    prerrequisitos: $("plan-prerrequisitos").value,
    historial: $("plan-historial").value,
    resueltos: $("plan-resueltos").value,
    disponibilidad: $("plan-disponibilidad").value,
    verificaciones: $("plan-verificaciones").value,
    parametros: $("plan-parametros").value,
  };
  if ($("plan-salida").checked) ops.salida = $("plan-salida-nombre").value;
  if (!ops.hoy) {
    $("out-plan").innerHTML = '<div class="aviso error"><b>--hoy es obligatorio</b> en el subcomando plan.</div>';
    return;
  }
  ejecutar("plan", ops);
};
$("btn-replanificar").onclick = () => {
  const ops = {
    "plan-vigente": $("rep-plan-vigente").value.trim(),
    hoy: $("rep-hoy").value.trim(),
    dias: $("rep-dias").value,
    nivel: $("rep-nivel").value,
    catalogo: $("rep-catalogo").value,
    prerrequisitos: $("rep-prerrequisitos").value,
    historial: $("rep-historial").value,
    resueltos: $("rep-resueltos").value,
    disponibilidad: $("rep-disponibilidad").value,
    verificaciones: $("rep-verificaciones").value,
    parametros: $("rep-parametros").value,
  };
  if ($("rep-salida").checked) ops.salida = $("rep-salida-nombre").value;
  if (!ops.plan_vigente) {
    $("out-replanificar").innerHTML = '<div class="aviso error"><b>--plan-vigente es obligatorio</b> en el subcomando replanificar.</div>';
    return;
  }
  if (!ops.hoy) {
    $("out-replanificar").innerHTML = '<div class="aviso error"><b>--hoy es obligatorio</b> en el subcomando replanificar.</div>';
    return;
  }
  ejecutar("replanificar", ops);
};
$("dato-nombre").onchange = cargarEditor;
$("btn-dato-recargar").onclick = cargarEditor;
$("btn-dato-guardar").onclick = guardarEditor;
$("btn-demo").onclick = cargarDemo;
$("btn-catalogo-subir").onclick = subirCatalogo;

arrancar();
