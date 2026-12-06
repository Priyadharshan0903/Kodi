"use strict";
(() => {
  const desk = document.querySelector("#demo");
  const line = document.querySelector("#line");
  const handle = document.querySelector("#handle");
  const toggle = document.querySelector("#toggle-line");
  const auto = document.querySelector("#autohide");
  let opening, closing;
  function show(open) {
    clearTimeout(opening);
    clearTimeout(closing);
    if (!open && line.contains(document.activeElement))
      handle.focus({ preventScroll: true });
    line.inert = !open;
    line.classList.toggle("open", open);
    line.setAttribute("aria-hidden", String(!open));
    for (const button of [handle, toggle])
      button.setAttribute("aria-expanded", String(open));
    handle.setAttribute(
      "aria-label",
      open ? "Hide clothesline" : "Show clothesline",
    );
    toggle.textContent = open ? "Hide line ↑" : "Show line ↓";
  }
  function scheduleClose(event) {
    if (
      event.pointerType !== "mouse" ||
      !auto.checked ||
      desk.dataset.dragging ||
      line.querySelector(":focus-visible")
    )
      return;
    clearTimeout(opening);
    clearTimeout(closing);
    closing = setTimeout(() => show(false), 700);
  }
  const bar = desk.querySelector(".menubar");
  bar.addEventListener("pointerenter", (event) => {
    clearTimeout(closing);
    if (event.pointerType === "mouse" && line.inert)
      opening = setTimeout(() => show(true), 300);
  });
  bar.addEventListener("pointerleave", scheduleClose);
  line.addEventListener("pointerenter", () => clearTimeout(closing));
  line.addEventListener("focusin", () => clearTimeout(closing));
  line.addEventListener("pointerleave", scheduleClose);
  desk.addEventListener("dragstart", () => clearTimeout(closing));
  desk.addEventListener("kodi:reveal", () => show(true));
  auto.addEventListener("change", () => clearTimeout(closing));
  for (const button of [handle, toggle])
    button.addEventListener("click", () =>
      show(!line.classList.contains("open")),
    );
  desk.addEventListener("keydown", (event) => {
    if (event.key === "Escape") show(false);
  });
  desk.querySelector(".hero-line").onclick = () => {
    show(true);
    (line.querySelector(".shot") || handle).focus({ preventScroll: true });
  };
  show(false);
  const frames = document.querySelector("#frame"),
    clips = document.querySelector("#clip");
  const presets = {
    minimal: ["borderless", "peg"],
    gallery: ["borderless", "none"],
    original: ["paper", "peg"],
  };
  function appearance(name) {
    if (presets[name]) [frames.value, clips.value] = presets[name];
    for (const el of [desk, document.querySelector("#mini")]) {
      Object.assign(el.dataset, {
        preset: name,
        frame: frames.value,
        clip: clips.value,
      });
    }
    for (const b of document.querySelectorAll("[data-look]"))
      b.setAttribute("aria-pressed", String(b.dataset.look === name));
  }
  for (const b of document.querySelectorAll("[data-look]"))
    b.onclick = () => appearance(b.dataset.look);
  for (const control of [frames, clips])
    control.onchange = () => appearance("custom");
  document.querySelector("#copy-commands").onclick = async () => {
    const code = document.querySelector("#commands"),
      message = document.querySelector("#copy-status");
    try {
      await navigator.clipboard.writeText(code.textContent);
      message.textContent = "Commands copied.";
    } catch {
      const range = document.createRange();
      range.selectNodeContents(code);
      const s = window.getSelection();
      s.removeAllRanges();
      s.addRange(range);
      message.textContent =
        "Commands selected. Use Copy to put them on the clipboard.";
    }
  };
  for (const button of document.querySelectorAll("[data-close]"))
    button.onclick = () => button.closest("dialog").close();
})();
