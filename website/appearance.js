"use strict";
(() => {
  const $ = (id) => document.getElementById(id);
  const desk = $("demo"),
    line = $("line-items");
  // Keep these values in step with Configuration.apply in Sources/Preferences.swift.
  const minimal = {
    frame: "borderless",
    clip: "peg",
    rail: "curved",
    height: 104,
    spacing: 22,
    radius: 10,
    "paper-width": 5,
    "clip-scale": 72,
    opacity: 100,
    shadow: 24,
    "rail-opacity": 85,
    names: false,
    sway: false,
  };
  const presets = {
    minimal,
    gallery: {
      ...minimal,
      clip: "none",
      rail: "none",
      height: 154,
      names: true,
    },
    original: {
      ...minimal,
      frame: "paper",
      height: 100,
      radius: 0,
      "clip-scale": 100,
      shadow: 30,
      sway: true,
    },
  };
  const controls = Object.keys(minimal);
  const keysWithPercent = ["opacity", "shadow", "clip-scale", "rail-opacity"];
  const fields = controls.map((key) => {
    const input = $(key);
    const label = input.closest("label");
    return { key, input, label, output: label.querySelector("output") };
  });
  const browse = $("browse-line");
  browse.onchange = () => {
    const card = line.children[browse.selectedIndex - 1];
    if (!card) return;
    line.scrollLeft =
      card.offsetLeft + (card.offsetWidth - line.clientWidth) / 2;
    card.querySelector(".shot").focus({ preventScroll: true });
    browse.selectedIndex = 0;
  };
  const reverse = $("reverse-scroll");
  line.addEventListener(
    "wheel",
    (event) => {
      if (
        !reverse.checked ||
        event.ctrlKey ||
        !event.cancelable ||
        line.scrollWidth <= line.clientWidth
      )
        return;
      const horizontal =
        event.shiftKey && !event.deltaX ? event.deltaY : event.deltaX;
      if (
        !horizontal ||
        (!event.shiftKey && Math.abs(horizontal) < Math.abs(event.deltaY))
      )
        return;
      event.preventDefault();
      const unit =
        event.deltaMode === 1
          ? 16
          : event.deltaMode === 2
            ? line.clientWidth
            : 1;
      line.scrollLeft -= horizontal * unit;
    },
    { passive: false },
  );
  let state = { ...minimal };
  function layout(container, scale) {
    const width = container.clientWidth;
    if (!width) return;
    const positions = Array.from(container.children, (card) => {
      const t = Math.min(
        1,
        Math.max(
          0,
          (card.offsetLeft + card.offsetWidth / 2 - container.scrollLeft) /
            width,
        ),
      );
      return state.rail === "curved" ? 4 * 56 * scale * t * (1 - t) : 0;
    });
    Array.from(container.children).forEach((card, i) =>
      card.style.setProperty("--drop", positions[i] + "px"),
    );
  }
  let frame;
  function scheduleLayout() {
    if (frame !== undefined) return;
    frame = requestAnimationFrame(() => {
      frame = undefined;
      const overflow = line.scrollWidth - line.clientWidth;
      browse.hidden = overflow <= 1;

      layout(line, 1);
    });
  }
  line.addEventListener("scroll", scheduleLayout, { passive: true });
  window.addEventListener("resize", scheduleLayout);
  if (window.ResizeObserver) {
    const observer = new ResizeObserver(scheduleLayout);
    observer.observe(line);
  }
  desk.addEventListener("kodi:linechange", () => {
    const options = Array.from(
      line.children,
      (card, index) =>
        new Option(
          index + 1 + " · " + card.querySelector("img").alt,
          card.dataset.id,
        ),
    );
    browse.replaceChildren(browse.firstElementChild, ...options);
    scheduleLayout();
  });
  function render() {
    const preset =
      Object.keys(presets).find((name) =>
        controls.every((key) => state[key] === presets[name][key]),
      ) || "custom";
    for (const key of ["clip", "frame", "rail", "names", "sway"])
      desk.dataset[key] = state[key];
    desk.dataset.preset = preset;
    for (const key of controls.filter((k) => typeof minimal[k] === "number")) {
      const value = keysWithPercent.includes(key)
        ? state[key] / 100
        : state[key];
      desk.style.setProperty("--" + key, value);
    }
    desk
      .querySelector(".rope path")
      .setAttribute(
        "d",
        state.rail === "straight" ? "M0 14 H1000" : "M0 14 Q500 126 1000 14",
      );
    for (const { key, input, label, output } of fields) {
      if (input.type === "checkbox") input.checked = state[key];
      else input.value = state[key];
      if (output)
        output.value =
          state[key] + (keysWithPercent.includes(key) ? "%" : " pt");
      if (key === "paper-width") label.hidden = state.frame !== "paper";
      if (key === "clip-scale") label.hidden = state.clip === "none";
      if (key === "rail-opacity") label.hidden = state.rail === "none";
    }
    for (const btn of document.querySelectorAll("[data-look]"))
      btn.setAttribute("aria-pressed", String(btn.dataset.look === preset));
    $("custom-look").hidden = preset !== "custom";
    scheduleLayout();
  }
  for (const btn of document.querySelectorAll("[data-look]"))
    btn.onclick = () => {
      state = { ...presets[btn.dataset.look] };
      render();
    };
  for (const { key, input } of fields) {
    input.addEventListener(input.type === "range" ? "input" : "change", () => {
      state[key] =
        input.type === "checkbox"
          ? input.checked
          : input.type === "range"
            ? input.valueAsNumber
            : input.value;
      render();
    });
  }
  render();
})();
