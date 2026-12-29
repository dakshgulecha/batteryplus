const $ = (selector) => document.querySelector(selector);
const $$ = (selector) => [...document.querySelectorAll(selector)];

const root = document.documentElement;
const town = $("#town");
const is_calm = matchMedia("(prefers-reduced-motion: reduce)").matches;
const is_tall = matchMedia("(max-aspect-ratio: 1/1)");

// Phones get a taller town, with the same things in different places.
function arrange() {
  root.classList.toggle("portrait", is_tall.matches);
  town.setAttribute("viewBox", is_tall.matches ? "0 0 800 1740" : "0 0 1600 900");

  for (const item of $$(".item")) {
    const place = placeOf(item);
    const scale = /scale\((.+?)\)/.exec(place)?.[1] ?? 1;
    item.setAttribute("transform", place);
    // Labels stay the same size, however small the thing they belong to is.
    item.style.setProperty("--g", 1 / scale);
  }
}

function placeOf(item) {
  return is_tall.matches ? item.dataset.port : item.dataset.land;
}

is_tall.addEventListener("change", arrange);
arrange();

// For screen readers.
function say(text) {
  $("#status").textContent = text;
}

function animate(element, frames, duration, easing = "ease-out") {
  if (!is_calm) element.animate(frames, { duration, easing });
}

function isPressKey(event) {
  return event.key === "Enter" || event.key === " ";
}

function onPress(element, action) {
  element.addEventListener("click", action);
  element.addEventListener("keydown", (event) => {
    if (!isPressKey(event)) return;
    event.preventDefault();
    action();
  });
}

const timers = new Map();

function showBriefly(element) {
  clearTimeout(timers.get(element));
  element.classList.remove("on");
  element.getBoundingClientRect();  // Restarts its animations.
  element.classList.add("on");
  timers.set(element, setTimeout(() => element.classList.remove("on"), 3600));
}

function pointIn(element, event) {
  const to_element = element.getScreenCTM().inverse();
  return new DOMPoint(event.clientX, event.clientY).matrixTransform(to_element);
}

// Notes: each feature plays its animation first, then its note goes up.
// Birds share one note, and so do balloons. It stays up while they're being played with.
const note = $("#note");
let note_timer;

function openNote(name, from, delay = 750) {
  clearTimeout(note_timer);
  if (note.open && note.dataset.showing === name) return;
  closeNote();

  note_timer = setTimeout(() => {
    const chosen = $(`#note-${name}`);
    for (const article of $$("#note article")) {
      article.hidden = article !== chosen;
    }
    note.setAttribute("aria-label", chosen.getAttribute("aria-label"));
    note.dataset.showing = name;
    note.show();
    placeNote(from);
  }, is_calm ? 0 : delay);
}

function closeNote() {
  clearTimeout(note_timer);
  if (note.open) note.close();
}

// Right beside the thing if there's room, otherwise above or below it.
function placeNote(from) {
  const gap = 18;
  const edge = 14;
  const tape = 14;
  const width = note.offsetWidth;
  const height = note.offsetHeight;
  const keepInside = (value, size, space) => Math.max(edge, Math.min(space - size - edge, value));

  // The sun's label is separate from the sun, so make room for both.
  const parts = from.dataset.note ? $$(`[data-note="${from.dataset.note}"]`) : [from];
  const boxes = parts.map((part) => part.getBoundingClientRect());
  const box = {
    left: Math.min(...boxes.map((b) => b.left)),
    right: Math.max(...boxes.map((b) => b.right)),
    top: Math.min(...boxes.map((b) => b.top)),
    bottom: Math.max(...boxes.map((b) => b.bottom)),
  };

  let left;
  let top = (box.top + box.bottom - height) / 2;
  if (box.right + gap + width + edge <= innerWidth) {
    left = box.right + gap;
  } else if (box.left - gap - width >= edge) {
    left = box.left - gap - width;
  } else {
    const has_room_below = innerHeight - box.bottom >= box.top;
    left = keepInside((box.left + box.right - width) / 2, width, innerWidth);
    top = has_room_below ? box.bottom + gap + tape : box.top - gap - height;
  }
  note.style.left = `${left}px`;
  note.style.top = `${keepInside(top, height, innerHeight)}px`;
}

addEventListener("resize", closeNote);
$("#close").addEventListener("click", closeNote);

addEventListener("keydown", (event) => {
  if (event.key === "Escape") closeNote();
});

document.addEventListener("click", (event) => {
  if (!event.target.closest("#note, [data-note], .download")) closeNote();
});

town.addEventListener("click", (event) => {
  const feature = event.target.closest("[data-note]");
  if (feature && feature !== battery) openNote(feature.dataset.note, feature);
});

town.addEventListener("keydown", (event) => {
  const feature = event.target.closest("[data-note]");
  if (feature && isPressKey(event)) openNote(feature.dataset.note, feature);
});

// Hovering over the question mark explains it. A tap does the same on phones, and another one hides it.
const why = $("#why");

why.addEventListener("click", () => why.classList.toggle("on"));
note.addEventListener("close", () => why.classList.remove("on"));

document.addEventListener("click", (event) => {
  if (!event.target.closest("#why, #whyText")) why.classList.remove("on");
});

// Windmill: live watts
onPress($("#mill"), () => {
  showBriefly($("#mill"));
  animate(
    $("#blades"),
    [{ transform: "rotate(0deg)" }, { transform: "rotate(1440deg)" }],
    3400,
    "cubic-bezier(.15, .6, .2, 1)",
  );
  say("46.2 watts in use right now");
});

// Tree: battery health
onPress($("#tree"), () => {
  showBriefly($("#tree"));
  say("Holds 3637 of 4382 milliamp hours");
});

// Battery: charge limit
const battery = $("#battery");
const level_start = -165;
const percent_width = 3.3;
let limit;
let drag = null;

// The lettering is drawn, so the number is put together from drawn digits. The last one is the percent sign.
function drawPercent() {
  const size = 0.62;
  const digits = [...String(limit), 10].map((digit) => $(`#n${digit}`));
  const widths = digits.map((digit) => digit.dataset.w * size);
  let x = -widths.reduce((sum, width) => sum + width) / 2;
  let drawing = "";

  digits.forEach((digit, i) => {
    drawing += `<use href="#${digit.id}" transform="translate(${x} 0) scale(${size})"/>`;
    x += widths[i];
  });
  $("#percent").innerHTML = drawing;
}

function setLimit(value) {
  limit = Math.max(10, Math.min(100, Math.round(value)));
  const edge = level_start + limit * percent_width;
  const flag_x = Math.max(-146, Math.min(150, edge));

  $("#levelBox").setAttribute("width", edge + (limit === 100 ? 210 : 190));
  $("#flag").setAttribute("transform", `translate(${flag_x} -180)`);
  battery.setAttribute("aria-valuenow", limit);
  battery.setAttribute("aria-valuetext", `${limit}%`);
  drawPercent();
}

battery.addEventListener("pointerdown", (event) => {
  drag = { start_x: event.clientX, has_moved: false };
  battery.setPointerCapture(event.pointerId);
});

battery.addEventListener("pointermove", (event) => {
  if (!drag) return;
  if (Math.abs(event.clientX - drag.start_x) > 4) drag.has_moved = true;
  if (drag.has_moved) setLimit((pointIn(battery, event).x - level_start) / percent_width);
});

battery.addEventListener("pointerup", () => {
  // A drag sets the limit, and a plain click explains it.
  if (drag && !drag.has_moved) openNote("limit", battery, 0);
  drag = null;
});

battery.addEventListener("pointercancel", () => {
  drag = null;
});

battery.addEventListener("keydown", (event) => {
  const new_limit = {
    ArrowRight: limit + 1,
    ArrowUp: limit + 1,
    ArrowLeft: limit - 1,
    ArrowDown: limit - 1,
    PageUp: limit + 10,
    PageDown: limit - 10,
    Home: 10,
    End: 100,
  }[event.key];

  if (new_limit === undefined) return;
  event.preventDefault();
  setLimit(new_limit);
});

setLimit(60);

// Balloons: apps using energy
for (const balloon of $$(".balloon")) {
  const body = balloon.querySelector(".pop");
  const burst = balloon.querySelector(".burst");
  let is_popped = false;

  onPress(balloon, () => {
    if (is_popped) return;
    is_popped = true;
    body.style.opacity = 0;
    animate(body, [{ transform: "none", opacity: 1 }, { transform: "scale(1.4)", opacity: 0 }], 140);
    burst.animate([{ opacity: 1 }, { opacity: 1, offset: 0.7 }, { opacity: 0 }], 900);

    setTimeout(() => {
      is_popped = false;
      body.style.opacity = 1;
      animate(
        body,
        [{ transform: "scale(0)" }, { transform: "scale(1.12)", offset: 0.7 }, { transform: "none" }],
        700,
      );
    }, 3500);
  });
}

// Birds: menu bar. Each one shows or hides its own sign.
for (const bird of $$(".bird")) {
  onPress(bird, () => {
    bird.setAttribute("aria-pressed", bird.classList.toggle("on"));
    animate(
      bird.querySelector(".hop"),
      [{ transform: "none" }, { transform: "translateY(-26px) rotate(-8deg)" }, { transform: "none" }],
      420,
    );
  });
}

// Cat: Caffeinate
onPress($("#cat"), () => {
  $("#cat").setAttribute("aria-checked", $("#cat").classList.toggle("on"));
});

// Sun: Low Power Mode
onPress($("#sky"), () => {
  $("#sky").setAttribute("aria-checked", root.classList.toggle("night"));
});

// Just for fun
$("#snail").addEventListener("click", () => {
  const hidden = "translateY(7px)";
  animate(
    $(".shell"),
    [
      { transform: "none" },
      { transform: hidden, offset: 0.15 },
      { transform: hidden, offset: 0.85 },
      { transform: "none" },
    ],
    1600,
  );
});

for (const cloud of $$(".cloud")) {
  let x = 0;
  let y = 0;
  let grabbed_at = null;

  cloud.addEventListener("pointerdown", (event) => {
    const point = pointIn(town, event);
    grabbed_at = { x: point.x - x, y: point.y - y };
    cloud.setPointerCapture(event.pointerId);
  });

  cloud.addEventListener("pointermove", (event) => {
    if (!grabbed_at) return;
    const point = pointIn(town, event);
    x = point.x - grabbed_at.x;
    y = point.y - grabbed_at.y;
    cloud.setAttribute("transform", `translate(${x} ${y}) ${placeOf(cloud)}`);
  });

  for (const ending of ["pointerup", "pointercancel"]) {
    cloud.addEventListener(ending, () => {
      grabbed_at = null;
    });
  }
}

// Downloads
const is_mac = /Mac/.test(navigator.platform) && navigator.maxTouchPoints < 2;

if (!is_mac) {
  root.classList.add("elsewhere");
  $("#code").remove();
}

for (const link of $$(".download")) {
  if (is_mac) {
    link.addEventListener("click", () => openNote("download", link, 0));
  } else {
    link.setAttribute("href", "https://github.com/dakshgulecha/batteryplus");
    link.setAttribute("aria-label", "See it on GitHub");
  }
}
