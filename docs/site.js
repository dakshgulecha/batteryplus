const $ = (selector) => document.querySelector(selector);
const $$ = (selector) => [...document.querySelectorAll(selector)];
const calm = matchMedia("(prefers-reduced-motion: reduce)").matches;
const town = $("#town"), root = document.documentElement;

// Phones get a taller town, with the same things in different places.
const tall = matchMedia("(max-aspect-ratio: 1/1)");
function arrange() {
  root.classList.toggle("portrait", tall.matches);
  town.setAttribute("viewBox", tall.matches ? "0 0 800 1740" : "0 0 1600 900");
  for (const item of $$(".item")) {
    const place = tall.matches ? item.dataset.port : item.dataset.land;
    item.setAttribute("transform", place);
    // Labels stay the same size, however small the thing they belong to is.
    item.style.setProperty("--g", 1 / Number(/scale\((.+?)\)/.exec(place)?.[1] ?? 1));
  }
}
tall.addEventListener("change", arrange);
arrange();

function say(text) { $("#status").textContent = text; }

function animate(element, frames, duration, options = {}) {
  if (!calm) return element.animate(frames, { duration, easing: "ease-out", ...options });
}

function onPress(element, action) {
  element.addEventListener("click", action);
  element.addEventListener("keydown", (event) => {
    if (event.key !== "Enter" && event.key !== " ") return;
    event.preventDefault();
    action(event);
  });
}

const timers = new Map();
function showFor(element, time) {
  clearTimeout(timers.get(element));
  element.classList.remove("on");
  element.getBoundingClientRect();
  element.classList.add("on");
  timers.set(element, setTimeout(() => element.classList.remove("on"), time));
}

// Notes: each feature plays its animation first, then its note goes up.
// Birds share one note, and so do balloons. It stays up while they're being played with.
const note = $("#note");
let waiting;

function openNote(name, from, delay = 750) {
  clearTimeout(waiting);
  if (note.open && note.dataset.showing === name) return;
  closeNote();
  waiting = setTimeout(() => {
    for (const article of $$("#note article")) article.hidden = article.id !== `note-${name}`;
    note.setAttribute("aria-label", $(`#note-${name}`).getAttribute("aria-label"));
    note.dataset.showing = name;
    note.show();
    placeNote(from);
  }, calm ? 0 : delay);
}

function closeNote() {
  clearTimeout(waiting);
  if (note.open) note.close();
}

// Right beside the thing if there's room, otherwise above or below it.
function placeNote(from) {
  // The sun's label is separate from the sun, so make room for both.
  const parts = from.dataset.note ? $$(`[data-note="${from.dataset.note}"]`) : [from];
  const boxes = parts.map((part) => part.getBoundingClientRect());
  const box = {
    left: Math.min(...boxes.map((b) => b.left)), right: Math.max(...boxes.map((b) => b.right)),
    top: Math.min(...boxes.map((b) => b.top)), bottom: Math.max(...boxes.map((b) => b.bottom)),
  };
  box.width = box.right - box.left;
  box.height = box.bottom - box.top;
  const width = note.offsetWidth, height = note.offsetHeight, gap = 18, edge = 14;
  const clamp = (value, size, space) => Math.max(edge, Math.min(space - size - edge, value));
  let left, top = clamp(box.top + box.height / 2 - height / 2, height, innerHeight);
  if (box.right + gap + width + edge <= innerWidth) left = box.right + gap;
  else if (box.left - gap - width >= edge) left = box.left - gap - width;
  else {
    left = clamp(box.left + box.width / 2 - width / 2, width, innerWidth);
    const below = innerHeight - box.bottom, tape = 14;
    top = clamp(below >= box.top ? box.bottom + gap + tape : box.top - gap - height, height, innerHeight);
  }
  note.style.left = `${left}px`;
  note.style.top = `${top}px`;
}

addEventListener("resize", closeNote);

$("#close").addEventListener("click", closeNote);
addEventListener("keydown", (event) => { if (event.key === "Escape") closeNote(); });
document.addEventListener("click", (event) => {
  if (!event.target.closest("#note, [data-note], .download")) closeNote();
});

town.addEventListener("click", (event) => {
  const feature = event.target.closest("[data-note]");
  if (feature && feature.id !== "battery") openNote(feature.dataset.note, feature);
});
town.addEventListener("keydown", (event) => {
  const feature = event.target.closest("[data-note]");
  if (feature && (event.key === "Enter" || event.key === " ")) openNote(feature.dataset.note, feature);
});

function point(event) {
  return new DOMPoint(event.clientX, event.clientY).matrixTransform(town.getScreenCTM().inverse());
}

// Windmill: live watts
onPress($("#mill"), () => {
  showFor($("#mill"), 3600);
  animate($("#blades"), [{ transform: "rotate(0deg)" }, { transform: "rotate(1440deg)" }], 3400, { easing: "cubic-bezier(.15, .6, .2, 1)" });
  say("46.2 watts in use right now");
});

// Tree: battery health
onPress($("#tree"), () => {
  showFor($("#tree"), 3600);
  say("Holds 3637 of 4382 milliamp hours");
});

// Battery: charge limit
const battery = $("#battery");
let limit = 60, dragging = false, moved = false, startX = 0;

// The lettering is drawn, so the number is put together from drawn digits.
function drawPercent() {
  const digits = [...String(limit)].map(Number).concat(10), size = 0.62;
  const widths = digits.map((digit) => Number($(`#n${digit}`).dataset.w) * size);
  let x = -widths.reduce((a, b) => a + b) / 2;
  $("#percent").innerHTML = digits.map((digit, i) => {
    const use = `<use href="#n${digit}" transform="translate(${x} 0) scale(${size})"/>`;
    x += widths[i];
    return use;
  }).join("");
}

function setLimit(value) {
  limit = Math.max(10, Math.min(100, Math.round(value)));
  const edge = -165 + limit * 3.3;
  $("#levelBox").setAttribute("width", edge + 190 + (limit === 100 ? 20 : 0));
  $("#flag").setAttribute("transform", `translate(${Math.max(-146, Math.min(150, edge))} -180)`);
  drawPercent();
  battery.setAttribute("aria-valuenow", limit);
  battery.setAttribute("aria-valuetext", `${limit}%`);
}

function dragLimit(event) {
  const x = new DOMPoint(event.clientX, event.clientY).matrixTransform(battery.getScreenCTM().inverse()).x;
  setLimit((x + 165) / 3.3);
}

battery.addEventListener("pointerdown", (event) => {
  dragging = true;
  moved = false;
  startX = event.clientX;
  battery.setPointerCapture(event.pointerId);
});
battery.addEventListener("pointermove", (event) => {
  if (!dragging) return;
  if (Math.abs(event.clientX - startX) > 4) moved = true;
  if (moved) dragLimit(event);
});
battery.addEventListener("pointerup", () => {
  // A drag sets the limit, and a plain click explains it.
  if (dragging && !moved) openNote("limit", battery, 0);
  dragging = false;
});
battery.addEventListener("pointercancel", () => { dragging = false; });
battery.addEventListener("keydown", (event) => {
  const change = { ArrowRight: 1, ArrowUp: 1, ArrowLeft: -1, ArrowDown: -1, PageUp: 10, PageDown: -10 }[event.key];
  if (event.key === "Home") setLimit(10);
  else if (event.key === "End") setLimit(100);
  else if (change) setLimit(limit + change);
  else return;
  event.preventDefault();
});

setLimit(limit);

// Balloons: apps using energy
for (const balloon of $$(".balloon")) {
  const body = balloon.querySelector(".pop"), burst = balloon.querySelector(".burst");
  let popped = false;
  onPress(balloon, () => {
    if (popped) return;
    popped = true;
    body.style.opacity = 0;
    animate(body, [{ transform: "none", opacity: 1 }, { transform: "scale(1.4)", opacity: 0 }], 140);
    burst.animate([{ opacity: 1 }, { opacity: 1, offset: 0.7 }, { opacity: 0 }], 900);
    setTimeout(() => {
      popped = false;
      body.style.opacity = 1;
      animate(body, [{ transform: "scale(0)" }, { transform: "scale(1.12)", offset: 0.7 }, { transform: "none" }], 700);
    }, 3500);
  });
}

// Birds: menu bar. Each one shows or hides its own sign.
for (const bird of $$(".bird")) {
  onPress(bird, () => {
    bird.setAttribute("aria-pressed", bird.classList.toggle("on"));
    animate(bird.querySelector(".hop"), [{ transform: "none" }, { transform: "translateY(-26px) rotate(-8deg)" }, { transform: "none" }], 420);
  });
}

// Cat: Caffeinate. Sun: Low Power Mode.
onPress($("#cat"), () => $("#cat").setAttribute("aria-checked", $("#cat").classList.toggle("on")));
onPress($("#sky"), () => $("#sky").setAttribute("aria-checked", root.classList.toggle("night")));

// Just for fun
$("#snail").addEventListener("click", () => {
  animate($(".shell"), [{ transform: "none" }, { transform: "translateY(7px)", offset: 0.15 }, { transform: "translateY(7px)", offset: 0.85 }, { transform: "none" }], 1600);
});

for (const cloud of $$(".cloud")) {
  const move = { x: 0, y: 0 };
  let from = null;
  cloud.addEventListener("pointerdown", (event) => {
    const p = point(event);
    from = { x: p.x - move.x, y: p.y - move.y };
    cloud.setPointerCapture(event.pointerId);
  });
  cloud.addEventListener("pointermove", (event) => {
    if (!from) return;
    const p = point(event);
    Object.assign(move, { x: p.x - from.x, y: p.y - from.y });
    cloud.setAttribute("transform", `translate(${move.x} ${move.y}) ${tall.matches ? cloud.dataset.port : cloud.dataset.land}`);
  });
  for (const end of ["pointerup", "pointercancel"]) cloud.addEventListener(end, () => { from = null; });
}

// Downloads
const isMac = /Mac/.test(navigator.platform) && navigator.maxTouchPoints < 2;
if (!isMac) {
  root.classList.add("elsewhere");
  $("#code").remove();
}
for (const link of $$(".download")) {
  if (!isMac) {
    link.setAttribute("href", "https://github.com/dakshgulecha/batteryplus");
    link.setAttribute("aria-label", "See it on GitHub");
    continue;
  }
  link.addEventListener("click", () => {
    openNote("download", link, 0);
  });
}
