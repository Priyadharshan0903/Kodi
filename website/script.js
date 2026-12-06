"use strict";
(() => {
  const desk = document.querySelector("#demo");
  const line = document.querySelector("#line");
  const handle = document.querySelector("#handle");
  const toggle = document.querySelector("#toggle-line");
  const auto = document.querySelector("#autohide");
  const panel = document.querySelector("#desktop-appearance");
  const openers = desk.querySelectorAll('[aria-controls="desktop-appearance"]');
  const closeAppearance = document.querySelector("#close-appearance");
  let opener;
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
  const bar = desk.querySelector(".menubar");
  function scheduleClose() {
    clearTimeout(closing);
    if (!auto.checked || !panel.hidden) return;
    closing = setTimeout(() => {
      if (
        desk.dataset.dragging ||
        bar.matches(":hover") ||
        line.matches(":hover") ||
        line.querySelector(":focus-visible")
      )
        return;
      show(false);
    }, 700);
  }
  function leave(event) {
    if (event.pointerType !== "mouse") return;
    clearTimeout(opening);
    scheduleClose();
  }
  const hoverWidth = document.querySelector("#hover-width");
  const hoverOutput = document.querySelector('output[for="hover-width"]');
  hoverWidth.oninput = () => {
    hoverOutput.value = hoverWidth.value + "%";
  };
  let insideTrigger = false;
  function trackTrigger(event) {
    if (event.pointerType !== "mouse") return;
    const rect = bar.getBoundingClientRect();
    // Use the Mac app's 96-point fallback since a webpage cannot measure the camera housing.
    const halfWidth = (48 * hoverWidth.valueAsNumber) / 100;
    const inside =
      !event.buttons &&
      (event.target === bar || handle.contains(event.target)) &&
      Math.abs(event.clientX - (rect.left + rect.width / 2)) <= halfWidth;
    if (inside === insideTrigger) return;
    insideTrigger = inside;
    clearTimeout(opening);
    if (inside) {
      clearTimeout(closing);
      if (line.inert) opening = setTimeout(() => show(true), 300);
    }
  }
  bar.addEventListener("pointerenter", trackTrigger);
  bar.addEventListener("pointermove", trackTrigger);
  bar.addEventListener("pointerleave", (event) => {
    if (event.pointerType === "mouse") insideTrigger = false;
    leave(event);
  });
  line.addEventListener("pointerenter", () => clearTimeout(closing));
  line.addEventListener("focusin", () => clearTimeout(closing));
  line.addEventListener("pointerleave", leave);
  line.addEventListener("focusout", scheduleClose);
  desk.addEventListener("dragstart", () => clearTimeout(closing));
  desk.addEventListener("dragend", scheduleClose);
  desk.addEventListener("kodi:reveal", () => {
    show(true);
    scheduleClose();
  });
  auto.addEventListener("change", scheduleClose);
  function editAppearance(open, restoreFocus = true) {
    panel.hidden = !open;
    for (const button of openers)
      button.setAttribute("aria-expanded", String(open));
    if (open) {
      show(true);
      closeAppearance.focus({ preventScroll: true });
    } else {
      if (restoreFocus)
        (opener.closest("[hidden]") ? openers[0] : opener).focus({
          preventScroll: true,
        });
      scheduleClose();
    }
  }
  for (const button of openers)
    button.addEventListener("click", () => {
      opener = button;
      if (desk.querySelector(".window-picker"))
        document.querySelector("#cancel-window").click();
      editAppearance(panel.hidden);
    });
  closeAppearance.onclick = () => editAppearance(false);
  document.addEventListener(
    "click",
    (event) => {
      if (
        !panel.hidden &&
        (!desk.contains(event.target) ||
          event.target.closest("[data-mode], .desk-foot a"))
      )
        editAppearance(false, false);
    },
    true,
  );
  document.addEventListener("focusin", (event) => {
    if (!panel.hidden && !desk.contains(event.target))
      editAppearance(false, false);
  });
  for (const button of [handle, toggle])
    button.addEventListener("click", () =>
      show(!line.classList.contains("open")),
    );
  document.addEventListener("keydown", (event) => {
    if (
      event.key !== "Escape" ||
      document.querySelector("dialog[open], .window-picker")
    )
      return;
    if (!panel.hidden) editAppearance(false);
    else if (desk.contains(event.target)) show(false);
  });
  show(false);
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
