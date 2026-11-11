// Workflow canvas dashboard. Draws states and transitions onto one <canvas>, nowhere else.
//
// Input contract (provisional — the LLM step that produces it isn't built yet):
// {
//   "name": "Invoice approval",                       // optional, shown in the header
//   "states": [
//     { "id": "draft", "name": "Draft", "initial": true, "x": 80, "y": 120 }   // x/y optional
//   ],
//   "transitions": [
//     { "from": "draft", "to": "review", "name": "Submit", "automatic": false } // name/automatic optional
//   ]
// }
// States without x/y get a left-to-right layered layout. Display only: nothing here
// reads from or writes to the vault.

const BOX_W = 150;
const BOX_H = 52;
const COL_GAP = 90;
const ROW_GAP = 36;
const MARGIN = 40;

let currentSpec = null;

function OnNewDashboard(dashboard) {
  dashboard.Events.Register(MFiles.Event.Started, () => {
    window.addEventListener('resize', () => draw());
    const passed = dashboard.CustomData && dashboard.CustomData.workflow;
    // No real data yet (the LLM step isn't built), so fall back to the sample spec.
    renderWorkflow(passed || SAMPLE_WORKFLOW);
  });
}

// Entry point for workflow data. Kept on window so a later LLM hookup (or a dev console)
// can push a new spec into an open dashboard.
function renderWorkflow(spec) {
  try {
    const errors = validate(spec);
    if (errors.length) throw new Error(errors.join(' · '));
    currentSpec = withLayout(spec);
    setStatus(`${spec.name ? spec.name + ' — ' : ''}${spec.states.length} states, ${spec.transitions.length} transitions`);
  } catch (err) {
    // Don't half-draw a bad spec: clear the canvas and say exactly what was wrong.
    currentSpec = null;
    setStatus('Could not draw workflow: ' + err.message, true);
    console.error(err);
  }
  draw();
}
window.renderWorkflow = renderWorkflow;

function validate(spec) {
  const errors = [];
  if (!spec || typeof spec !== 'object') return ['spec is not an object'];
  if (!Array.isArray(spec.states) || spec.states.length === 0) errors.push('states must be a non-empty array');
  if (!Array.isArray(spec.transitions)) errors.push('transitions must be an array');
  if (errors.length) return errors;

  const ids = new Set();
  for (const s of spec.states) {
    if (!s.id || !s.name) errors.push(`state missing id or name: ${JSON.stringify(s)}`);
    else if (ids.has(s.id)) errors.push(`duplicate state id "${s.id}"`);
    ids.add(s.id);
  }
  // LLM output can reference states it never declared — catch that here, not as a missing arrow.
  for (const t of spec.transitions) {
    if (!ids.has(t.from)) errors.push(`transition from unknown state "${t.from}"`);
    if (!ids.has(t.to)) errors.push(`transition to unknown state "${t.to}"`);
  }
  return errors;
}

// Layered layout: column = shortest hop distance from the initial state(s).
// Unreachable states go in a final column so they stay visible rather than vanish.
function withLayout(spec) {
  const out = new Map();
  const roots = spec.states.filter((s) => s.initial).map((s) => s.id);
  if (roots.length === 0) roots.push(spec.states[0].id);

  const depth = new Map(roots.map((id) => [id, 0]));
  const queue = [...roots];
  while (queue.length) {
    const id = queue.shift();
    for (const t of spec.transitions) {
      if (t.from === id && !depth.has(t.to)) {
        depth.set(t.to, depth.get(id) + 1);
        queue.push(t.to);
      }
    }
  }
  const maxDepth = Math.max(0, ...depth.values());
  const rows = new Map();
  for (const s of spec.states) {
    const col = depth.has(s.id) ? depth.get(s.id) : maxDepth + 1;
    const row = rows.get(col) || 0;
    rows.set(col, row + 1);
    const hasPos = Number.isFinite(s.x) && Number.isFinite(s.y);
    out.set(s.id, {
      ...s,
      x: hasPos ? s.x : MARGIN + col * (BOX_W + COL_GAP),
      y: hasPos ? s.y : MARGIN + row * (BOX_H + ROW_GAP),
    });
  }
  return { ...spec, stateById: out };
}

function draw() {
  const canvas = document.getElementById('wf-canvas');
  const ctx = canvas.getContext('2d');
  // Match the backing store to the CSS size × devicePixelRatio, or everything renders blurry.
  const dpr = window.devicePixelRatio || 1;
  const rect = canvas.getBoundingClientRect();
  canvas.width = Math.round(rect.width * dpr);
  canvas.height = Math.round(rect.height * dpr);
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  ctx.clearRect(0, 0, rect.width, rect.height);

  drawGrid(ctx, rect.width, rect.height);
  if (!currentSpec) return;

  const states = currentSpec.stateById;
  const pairs = new Set(currentSpec.transitions.map((t) => `${t.from}->${t.to}`));
  for (const t of currentSpec.transitions) {
    // A reverse pair (A->B and B->A) would draw as one line; nudge each side apart.
    const offset = pairs.has(`${t.to}->${t.from}`) && t.from !== t.to ? 8 : 0;
    drawTransition(ctx, states.get(t.from), states.get(t.to), t, offset);
  }
  for (const s of states.values()) drawState(ctx, s);
}

function drawGrid(ctx, w, h) {
  ctx.strokeStyle = '#eef1f5';
  ctx.lineWidth = 1;
  for (let x = 0; x < w; x += 20) line(ctx, x + 0.5, 0, x + 0.5, h);
  for (let y = 0; y < h; y += 20) line(ctx, 0, y + 0.5, w, y + 0.5);
}

function drawState(ctx, s) {
  ctx.fillStyle = s.initial ? '#e6f4ea' : '#f5f7fa';
  ctx.strokeStyle = s.initial ? '#1e7e34' : '#52606d';
  ctx.lineWidth = s.initial ? 2 : 1.25;
  roundRect(ctx, s.x, s.y, BOX_W, BOX_H, 8);
  ctx.fill();
  ctx.stroke();

  ctx.fillStyle = '#1f2933';
  ctx.font = '13px "Segoe UI", Tahoma, sans-serif';
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  ctx.fillText(fit(ctx, s.name, BOX_W - 16), s.x + BOX_W / 2, s.y + BOX_H / 2);
}

function drawTransition(ctx, a, b, t, offset) {
  ctx.strokeStyle = '#7b8794';
  ctx.fillStyle = '#7b8794';
  ctx.lineWidth = 1.5;
  ctx.setLineDash(t.automatic ? [6, 4] : []);

  if (a === b) {
    // Self-loop: a small arc off the top-right corner.
    ctx.beginPath();
    ctx.arc(a.x + BOX_W - 14, a.y, 14, Math.PI, 0.5 * Math.PI, false);
    ctx.stroke();
    ctx.setLineDash([]);
    return;
  }

  const ac = { x: a.x + BOX_W / 2, y: a.y + BOX_H / 2 };
  const bc = { x: b.x + BOX_W / 2, y: b.y + BOX_H / 2 };
  const len = Math.hypot(bc.x - ac.x, bc.y - ac.y) || 1;
  const nx = -(bc.y - ac.y) / len;
  const ny = (bc.x - ac.x) / len;
  const start = edgePoint(a, { x: bc.x + nx * offset, y: bc.y + ny * offset }, nx * offset, ny * offset);
  const end = edgePoint(b, { x: ac.x + nx * offset, y: ac.y + ny * offset }, nx * offset, ny * offset);

  line(ctx, start.x, start.y, end.x, end.y);
  ctx.setLineDash([]);
  arrowHead(ctx, start, end);

  if (t.name) {
    ctx.font = '11px "Segoe UI", Tahoma, sans-serif';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    // A reverse pair's two labels would land on the same midpoint; put each at 40% of its
    // own direction instead, which pulls them apart along the line.
    const at = offset ? 0.4 : 0.5;
    const lx = start.x + (end.x - start.x) * at;
    const ly = start.y + (end.y - start.y) * at;
    // White backing so the label stays readable whichever way the line runs under it.
    const w = ctx.measureText(t.name).width + 8;
    ctx.fillStyle = '#ffffff';
    ctx.fillRect(lx - w / 2, ly - 8, w, 16);
    ctx.fillStyle = '#52606d';
    ctx.fillText(t.name, lx, ly);
  }
}

// Where the line from a box's (offset) center toward `toward` crosses the box border.
function edgePoint(box, toward, ox, oy) {
  const cx = box.x + BOX_W / 2 + ox;
  const cy = box.y + BOX_H / 2 + oy;
  const dx = toward.x - cx;
  const dy = toward.y - cy;
  const scale = Math.min(
    dx === 0 ? Infinity : BOX_W / 2 / Math.abs(dx),
    dy === 0 ? Infinity : BOX_H / 2 / Math.abs(dy)
  );
  return { x: cx + dx * scale, y: cy + dy * scale };
}

function arrowHead(ctx, from, to) {
  const angle = Math.atan2(to.y - from.y, to.x - from.x);
  const size = 9;
  ctx.beginPath();
  ctx.moveTo(to.x, to.y);
  ctx.lineTo(to.x - size * Math.cos(angle - Math.PI / 7), to.y - size * Math.sin(angle - Math.PI / 7));
  ctx.lineTo(to.x - size * Math.cos(angle + Math.PI / 7), to.y - size * Math.sin(angle + Math.PI / 7));
  ctx.closePath();
  ctx.fill();
}

function line(ctx, x1, y1, x2, y2) {
  ctx.beginPath();
  ctx.moveTo(x1, y1);
  ctx.lineTo(x2, y2);
  ctx.stroke();
}

function roundRect(ctx, x, y, w, h, r) {
  ctx.beginPath();
  ctx.moveTo(x + r, y);
  ctx.arcTo(x + w, y, x + w, y + h, r);
  ctx.arcTo(x + w, y + h, x, y + h, r);
  ctx.arcTo(x, y + h, x, y, r);
  ctx.arcTo(x, y, x + w, y, r);
  ctx.closePath();
}

function fit(ctx, text, maxWidth) {
  if (ctx.measureText(text).width <= maxWidth) return text;
  let t = text;
  while (t.length > 1 && ctx.measureText(t + '…').width > maxWidth) t = t.slice(0, -1);
  return t + '…';
}

function setStatus(message, isError) {
  const el = document.getElementById('status');
  el.textContent = message;
  el.classList.toggle('error', Boolean(isError));
}
