// Draws the setup window. setup.swift calls show() with what's finished, and gets back which button was clicked.

const ink = "#231d2c";
const cream = "#f8f1e1";
const paper = "#fffaf0";
const purple = "#b55fd8";
const lavender = "#e4d3f2";
const yellow = "#ffd25e";
const soft = "#7b7186";
const wobble = `filter="url(#w)"`;

const battery_shape = "M190 362C240 358 300 364 356 360C370 360 374 370 373 384C375 400 372 414 374 426C372 440 362 444 350 443C300 446 240 441 194 444C180 444 175 436 176 424C173 408 177 394 175 380C176 367 180 362 190 362Z";
const battery_levels = [0.12, 0.415, 1];
const cable_shape = "M66 142V294C66 398 70 402 128 402H178";
const cable_parts = ["M66 142V247", "M66 247V294C66 398 70 402 128 402H178"];

const long_ago = -1e9;
const finished_at = [long_ago, long_ago];
let last_state = null;

// How long ago a step was finished decides where its animations are, so redrawing never restarts them.
function delay(start, wait = 0) {
  return `animation-delay:${Math.round(start + wait - performance.now())}ms`;
}

function write(x, y, size, text, { centered = false, color = ink } = {}) {
  const scale = size / 100;
  const known = [...text].filter((letter) => letters[letter]);
  const width = known.reduce((sum, letter) => sum + letters[letter].width * scale, 0);
  let left = centered ? x - width / 2 : x;
  let shapes = "";

  for (const letter of known) {
    shapes += `<path transform="translate(${left.toFixed(1)} ${y}) scale(${scale})" d="${letters[letter].shape}"/>`;
    left += letters[letter].width * scale;
  }
  return `
    <g fill="${color}" stroke="${color}" stroke-width="${0.55 / scale}" stroke-linejoin="round">
      ${shapes}
    </g>`;
}

function box(x, y, width, height, { radius, fill, line = 2.2 }) {
  return `
    <rect x="${x}" y="${y}" width="${width}" height="${height}" rx="${radius}"
      fill="${fill}" stroke="${ink}" stroke-width="${line}" ${wobble}/>`;
}

function cloud(x, y, scale, fill, stroke = ink) {
  return `
    <g transform="translate(${x} ${y}) scale(${scale})">
      <path d="M0 20C-14 18 -12 2 2 4C6 -10 26 -10 30 2C44 -4 54 10 44 20Z"
        fill="${fill}" stroke="${stroke}" stroke-width="${2.2 / scale}" ${wobble}/>
    </g>`;
}

function clickable(action, name, x, y, width, height, drawing) {
  return `
    <g class="button" role="button" tabindex="0" aria-label="${name}"
      data-action="${action}" data-bounds="${x},${y},${width},${height}">
      <rect x="${x}" y="${y}" width="${width}" height="${height}" fill="transparent"/>
      <g class="face">${drawing}</g>
      <rect class="ring" x="${x - 4}" y="${y - 4}" width="${width + 8}" height="${height + 8}" rx="14" fill="none"/>
    </g>`;
}

function button(action, name, x, y, width, text, { light = false } = {}) {
  const face = box(x, y, width, 36, { radius: 11, fill: light ? paper : purple });
  const label = write(x + width / 2, y + 25, 25, text, { centered: true, color: light ? ink : "#fff" });
  return clickable(action, name, x, y, width, 36, face + label);
}

// One long scribble across the whole battery. How much of it is drawn is the level.
function makeScribble() {
  const wiggles = [0, 3, -2, 4, -3, 1, -4, 2, 3, -1];
  let path = "M150 440";

  for (let i = 0, x = 150; x < 430; i++, x += 17) {
    const top = wiggles[i % 10];
    const bottom = wiggles[(i * 3 + 4) % 10];
    path += `L${x + 34 + top} ${359 + Math.abs(bottom)}`;
    path += `L${x + 17 + bottom} ${447 - Math.abs(top)}`;
  }
  return path;
}
const scribble = makeScribble();

// The hills and sky. They're only outlines until everything is set up, except clouds for finished steps.
function drawScenery(state, in_town) {
  const line = in_town ? ink : "#c9bfae";
  const puff = (x, y, scale, is_done) => {
    const is_filled = in_town || is_done;
    return cloud(x, y, scale, is_filled ? lavender : "none", is_filled ? ink : line);
  };
  const tufts = [[24, 430], [400, 392], [120, 452], [398, 474], [30, 486], [132, 496], [284, 492]];
  const grass = tufts.map(([x, y]) => `
    <path d="M${x} ${y}l4 -11l4 10l5 -9l2 11" fill="none"
      stroke="${in_town ? "#5c9a62" : line}" stroke-width="2.1" stroke-linecap="round"/>`);

  return `
    <rect width="430" height="510" fill="${in_town ? "url(#sky)" : cream}"/>
    <g ${in_town ? "" : `opacity=".75"`}>
      <circle cx="350" cy="346" r="33" fill="${in_town ? yellow : "none"}" stroke="${line}" stroke-width="2.2" ${wobble}/>
      ${puff(352, 112, 1, state.controls)}
      ${puff(128, 118, 0.8, state.icon)}
      <path d="M-9 356C60 316 130 350 220 334C320 316 380 346 440 326V520H-9Z"
        fill="${in_town ? "#7d5aa0" : cream}" stroke="${line}" stroke-width="2.3"/>
      <path d="M-9 378C100 346 260 384 440 354V520H-9Z"
        fill="${in_town ? "#8cc682" : cream}" stroke="${line}" stroke-width="2.5" ${wobble}/>
      ${grass.join("")}
    </g>`;
}

// What pops up once the town has been colored in.
function drawTownExtras(town_starts) {
  const pink = "#f6c1d8";
  const flowers = [[60, 452, pink], [92, 480, yellow], [352, 480, pink], [206, 470, yellow], [412, 440, "#fff"]];
  const extras = [
    cloud(318, 196, 0.75, lavender),
    cloud(250, 268, 0.55, lavender),
    ...flowers.map(([x, y, color]) => `
      <path d="M${x} ${y + 4}v14" stroke="#3f7d4a" stroke-width="2.4"/>
      <circle cx="${x}" cy="${y}" r="6" fill="${color}" stroke="${ink}" stroke-width="1.9"/>
      <circle cx="${x}" cy="${y}" r="1.8" fill="${ink}"/>`),
  ];
  return extras
    .map((extra) => `<g class="late" style="${delay(town_starts, 900)}">${extra}</g>`)
    .join("");
}

function drawHeading(state, in_town, count, reason) {
  let title = "Welcome to Battery+";
  let note = count ? "One more to go." : "Two quick things to set up.";

  if (count === 2) {
    title = "You're all set";
    note = "Click the battery in your menu bar.";
  } else if (reason) {
    ({ title, note } = reason);
  }
  return write(215, 56, 44, title, { centered: true, color: in_town ? "#fff" : ink })
    + write(215, 85, 25, note, { centered: true, color: in_town ? "#f0e3f7" : soft });
}

function drawCable(state) {
  const power = [state.icon, state.controls].map((is_done, i) => is_done ? `
    <path class="run" style="${delay(finished_at[i])}" pathLength="1" d="${cable_parts[i]}"
      fill="none" stroke="${purple}" stroke-width="8"/>` : "");

  return `
    <path d="${cable_shape}" fill="none" stroke="${ink}" stroke-width="13"/>
    <path d="${cable_shape}" fill="none" stroke="#e6dcc8" stroke-width="8"/>
    ${power.join("")}
    <path d="M57 114v-13M75 114v-13" stroke="${ink}" stroke-width="4" stroke-linecap="round"/>
    ${box(46, 113, 40, 30, { radius: 7, fill: state.icon ? yellow : paper, line: 2.6 })}`;
}

function drawStep(index, y, step, in_town) {
  const circle = (radius, fill) => `
    <circle cx="66" cy="${y}" r="${radius}" fill="${fill}" stroke="${ink}" stroke-width="2.8" ${wobble}/>`;

  if (step.is_done) {
    return circle(21, paper) + `
      <g class="pop" style="${delay(finished_at[index], 200)}">
        ${circle(20, purple)}
        <path d="M57 ${y}L64 ${y + 8}L77 ${y - 11}" fill="none" stroke="#fff" stroke-width="3.4"
          stroke-linecap="round" stroke-linejoin="round" ${wobble}/>
      </g>
      ${write(106, y + 9, 31, step.done_title, { color: in_town ? "#fff" : ink })}`;
  }
  return circle(21, paper)
    + write(66, y + 10, 31, String(index + 1), { centered: true })
    + write(106, y - 2, 31, step.title)
    + write(106, y + 25, 22, step.note, { color: step.note_color ?? soft })
    + step.action;
}

function iconStep(state) {
  return {
    is_done: state.icon,
    title: "Hide the old icon",
    done_title: "Old icon hidden",
    note: "Turn off Battery in Settings.",
    action: button("icon", "Open Menu Bar settings to hide the old icon", 308, 180, 94, "Open"),
  };
}

function controlsStep(state) {
  const came_for_low_power = state.reason === "lowPower";
  const is_about_limits = state.limits && !came_for_low_power;
  const name = state.limits ? "Allow charge limits and Low Power Mode" : "Allow Low Power Mode";

  let note = "Needs your password once.";
  if (state.declined) {
    note = "Not allowed yet. It's optional.";
  } else if (state.limits) {
    note = came_for_low_power ? "Covers charge limits too." : "Low Power too. Password once.";
  }
  return {
    is_done: state.controls,
    title: is_about_limits ? "Allow charge limits" : "Allow Low Power",
    done_title: is_about_limits ? "Limits allowed" : "Low Power allowed",
    note,
    note_color: state.declined ? "#b8304f" : soft,
    action: state.waiting
      ? write(355, 299, 25, "waiting...", { centered: true, color: soft })
      : button("allow", name, 308, 274, 94, state.declined ? "Try again" : "Allow"),
  };
}

// Points at Allow when the menu sent you here.
function drawArrow() {
  return `
    <path class="nudge" d="M352 236C346 246 350 256 354 266M345 257L355 268L363 255"
      fill="none" stroke="#e0533f" stroke-width="4" stroke-linecap="round" stroke-linejoin="round" ${wobble}/>`;
}

function drawBattery(in_town, count, latest) {
  const clip_id = in_town ? "town_battery" : "battery";
  const from = battery_levels[Math.max(0, count - 1)];
  const to = battery_levels[count];

  return `
    <clipPath id="${clip_id}"><path d="${battery_shape}"/></clipPath>
    <path d="${battery_shape}" fill="${paper}"/>
    <g clip-path="url(#${clip_id})">
      <path class="fill" style="--from:${from};--to:${to};${delay(latest, 450)}" pathLength="1" d="${scribble}"
        fill="none" stroke="${purple}" stroke-width="12.6" stroke-linejoin="round" stroke-linecap="round" ${wobble}/>
    </g>
    <path d="${battery_shape}" fill="none" stroke="${ink}" stroke-width="4.4"/>
    <path d="M383 388C393 390 393 416 383 418" fill="none" stroke="${ink}" stroke-width="5" stroke-linecap="round"/>`;
}

function drawProgress(count, latest) {
  const later = write(215, 484, 24, "finish later", { centered: true, color: soft })
    + `<path d="M173 491q42 4 84 -1" stroke="${soft}" stroke-width="1.4" fill="none"/>`;

  return `
    <g class="fade" style="${delay(latest, 1300)}">
      ${write(count ? 322 : 290, 411, 27, `${count} of 2`, { centered: true, color: soft })}
    </g>
    ${clickable("later", "Finish later", 163, 460, 104, 34, later)}`;
}

function drawScene(state, { in_town = false, town_starts = 0 } = {}) {
  const count = state.icon + state.controls;
  const latest = count ? Math.max(...finished_at) : long_ago;
  const reason = !state.controls && {
    lowPower: { title: "Low Power", note: "Enter your password once to use it." },
    limits: { title: "Lower limits", note: "Enter your password once to use them." },
  }[state.reason];

  let ending = "";
  if (in_town) {
    ending = button("done", "Done", 226, 384, 100, "Done", { light: true });
  } else if (count < 2) {
    ending = drawProgress(count, latest);
  }

  return `
    <svg width="430" height="510" viewBox="0 0 430 510">
      ${in_town ? `
        <defs>
          <linearGradient id="sky" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0" stop-color="#4a3a8c"/>
            <stop offset=".3" stop-color="#7a4fa8"/>
            <stop offset=".52" stop-color="#c96f9f"/>
            <stop offset=".68" stop-color="#f5a58c"/>
          </linearGradient>
        </defs>` : ""}
      ${drawScenery(state, in_town)}
      ${in_town ? drawTownExtras(town_starts) : ""}
      ${drawHeading(state, in_town, count, reason)}
      ${drawCable(state)}
      ${drawStep(0, 200, iconStep(state), in_town)}
      ${drawStep(1, 294, controlsStep(state), in_town)}
      ${reason && !state.waiting ? drawArrow() : ""}
      ${drawBattery(in_town, count, latest)}
      ${ending}
    </svg>`;
}

function describe(state) {
  if (state.icon && state.controls) return "You're all set. Click the battery in your menu bar.";
  return [
    state.icon && "Old icon hidden.",
    state.controls && "Controls allowed.",
    state.declined && "Not allowed. Everything else still works.",
    state.waiting && "Waiting for your password.",
    state.reason && !state.waiting && !state.controls && "Enter your password once to use this.",
  ].filter(Boolean).join(" ");
}

function show(state) {
  const page = document.querySelector("#page");
  const focused = document.activeElement?.dataset?.action;
  const is_complete = state.icon && state.controls;

  if (last_state) {
    if (state.icon && !last_state.icon) finished_at[0] = performance.now();
    if (state.controls && !last_state.controls) finished_at[1] = performance.now();
  }
  last_state = state;

  page.innerHTML = drawScene(state);
  if (is_complete) {
    const town_starts = Math.max(...finished_at) + 1850;
    page.firstElementChild.setAttribute("aria-hidden", "true");
    page.insertAdjacentHTML("beforeend", `
      <div class="town" style="${delay(town_starts)}">
        ${drawScene(state, { in_town: true, town_starts })}
      </div>`);
  }

  page.querySelector(`[data-action="${focused}"]`)?.focus();
  document.querySelector("#words").textContent = describe(state);

  const buttons = [...page.querySelectorAll("[data-bounds]")];
  send({ buttons: buttons.map((button) => button.dataset.bounds.split(",").map(Number)) });
}

function send(message) {
  window.webkit?.messageHandlers?.setup?.postMessage(message);
}

function press(event) {
  const pressed = event.target.closest?.("[data-action]");
  if (pressed) send({ click: pressed.dataset.action });
  return pressed;
}

addEventListener("click", press);
addEventListener("contextmenu", (event) => event.preventDefault());
addEventListener("keydown", (event) => {
  if (event.key === "Escape") send({ click: "later" });
  if (event.key !== "Enter" && event.key !== " ") return;

  event.preventDefault();
  const is_complete = last_state?.icon && last_state.controls;
  if (!press(event) && event.key === "Enter" && is_complete) send({ click: "done" });
});
