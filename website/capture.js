"use strict";
(() => {
  const desk = document.getElementById("demo");
  const status = document.getElementById("status");
  const buttons = [...document.querySelectorAll("[data-mode]")];
  const dialog = document.getElementById("crop-dialog");
  const surface = document.getElementById("crop-surface");
  const canvas = document.getElementById("frozen");
  const box = document.getElementById("crop-box");
  const save = document.getElementById("crop-save");
  let selection,
    anchor,
    sequence = 0,
    busy = false;
  const cancelWindow = document.getElementById("cancel-window");
  const windowButton = buttons.find(
    (button) => button.dataset.mode === "window",
  );
  let choosingWindow = false;

  function lock(value) {
    busy = value;
    for (const button of buttons) button.disabled = value;
  }
  function endWindowChoice() {
    choosingWindow = false;
    cancelWindow.hidden = true;
    for (const pick of desk.querySelectorAll(".window-picker")) pick.remove();
  }
  function release() {
    sequence++;
    endWindowChoice();
    canvas.width = canvas.height = 1;
    selection = anchor = null;
    delete save.dataset.writing;
    save.disabled = false;
    lock(false);
  }
  window.addEventListener("pagehide", () => {
    if (dialog.open) dialog.close();
    release();
  });

  // html2canvas stretches replaced images. Preserve the app's contain/cover
  // framing in the detached render tree without altering the live workspace.
  function prepareClone(doc, target) {
    if (target.classList.contains("window")) target.style.transform = "none";
    for (const button of target.querySelectorAll("[data-mode]"))
      button.disabled = false;
    for (const img of target.querySelectorAll("img")) {
      const style = doc.defaultView.getComputedStyle(img);
      if (!["cover", "contain"].includes(style.objectFit) || !img.offsetWidth)
        continue;
      const frame = doc.createElement("span");
      Object.assign(frame.style, {
        display: "block",
        width: style.width,
        height: style.height,
        borderRadius: style.borderRadius,
        backgroundColor: style.backgroundColor,
        backgroundImage: 'url("' + img.src + '")',
        backgroundSize: style.objectFit,
        backgroundPosition: style.objectPosition,
        backgroundRepeat: "no-repeat",
      });
      img.replaceWith(frame);
    }
  }
  async function snapshot(target) {
    if (!window.html2canvas) await import("./vendor/html2canvas-1.4.1.min.js");
    const { width, height } = target.getBoundingClientRect();
    if (!width || !height) throw new Error("Empty workspace");
    const scale = Math.min(
      window.devicePixelRatio || 1,
      2,
      Math.sqrt(8000000 / (width * height)),
    );
    return window.html2canvas(target, {
      scale,
      backgroundColor: null,
      logging: false,
      onclone: prepareClone,
      ignoreElements: (el) =>
        el.matches(
          "body > footer, body > dialog, main > :not(#demo), .window-picker, #cancel-window",
        ),
    });
  }

  function paintSelection() {
    Object.assign(box.style, {
      left: (100 * selection.x) / canvas.width + "%",
      top: (100 * selection.y) / canvas.height + "%",
      width: (100 * selection.w) / canvas.width + "%",
      height: (100 * selection.h) / canvas.height + "%",
    });
    document.getElementById("crop-size").textContent =
      selection.w + " × " + selection.h + " pixels";
    save.disabled = selection.w < 1 || selection.h < 1;
  }
  function point(event) {
    const rect = surface.getBoundingClientRect();
    const x = Math.round(
      ((event.clientX - rect.left) * canvas.width) / rect.width,
    );
    const y = Math.round(
      ((event.clientY - rect.top) * canvas.height) / rect.height,
    );
    return {
      x: Math.max(0, Math.min(canvas.width, x)),
      y: Math.max(0, Math.min(canvas.height, y)),
    };
  }
  function dragTo(event) {
    const end = point(event);
    selection = {
      x: Math.min(anchor.x, end.x),
      y: Math.min(anchor.y, end.y),
      w: Math.abs(end.x - anchor.x),
      h: Math.abs(end.y - anchor.y),
    };
    paintSelection();
  }
  surface.onpointerdown = (event) => {
    if (anchor || event.button !== 0 || !selection || save.dataset.writing)
      return;
    event.preventDefault();
    surface.focus();
    anchor = { ...point(event), id: event.pointerId, previous: selection };
    surface.setPointerCapture(event.pointerId);
    dragTo(event);
  };
  surface.onpointermove = (event) => {
    if (anchor?.id === event.pointerId) dragTo(event);
  };
  surface.onpointerup = (event) => {
    if (anchor?.id !== event.pointerId) return;
    dragTo(event);
    if (selection.w === 0 || selection.h === 0) selection = anchor.previous;
    anchor = null;
    paintSelection();
  };
  surface.onpointercancel = () => {
    if (anchor) {
      selection = anchor.previous;
      anchor = null;
      paintSelection();
    }
  };
  surface.onkeydown = (event) => {
    if (!selection || save.dataset.writing) return;
    if (event.key === "Enter") {
      event.preventDefault();
      save.click();
      return;
    }
    const deltas = {
      ArrowLeft: [-1, 0],
      ArrowRight: [1, 0],
      ArrowUp: [0, -1],
      ArrowDown: [0, 1],
    };
    const delta = deltas[event.key];
    if (!delta) return;
    event.preventDefault();
    const dx = delta[0] * Math.max(1, Math.round(canvas.width / 100)),
      dy = delta[1] * Math.max(1, Math.round(canvas.height / 100));
    if (event.shiftKey) {
      selection.w = Math.max(
        1,
        Math.min(canvas.width - selection.x, selection.w + dx),
      );
      selection.h = Math.max(
        1,
        Math.min(canvas.height - selection.y, selection.h + dy),
      );
    } else {
      selection.x = Math.max(
        0,
        Math.min(canvas.width - selection.w, selection.x + dx),
      );
      selection.y = Math.max(
        0,
        Math.min(canvas.height - selection.h, selection.y + dy),
      );
    }
    paintSelection();
  };
  dialog.addEventListener("close", () => {
    const wasSaving = Boolean(save.dataset.writing);
    release();
    if (!wasSaving) status.textContent = "Selection cancelled.";
    buttons
      .find((button) => button.dataset.mode === "selection")
      .focus({ preventScroll: true });
  });
  async function publish(source, label, job) {
    const blob = await new Promise((resolve, reject) =>
      source.toBlob(
        (value) =>
          value ? resolve(value) : reject(new Error("PNG encoding failed")),
        "image/png",
      ),
    );
    if (job !== sequence) return;
    const stamp = new Date().toISOString().replace(/[:.]/g, "-");
    desk.dispatchEvent(
      new CustomEvent("kodi:captured", {
        detail: new File([blob], label + " " + stamp + ".png", {
          type: "image/png",
        }),
      }),
    );
  }
  save.onclick = async () => {
    if (!selection || save.disabled) return;
    const job = sequence,
      region = selection;
    save.disabled = true;
    save.dataset.writing = "true";
    try {
      const output = document.createElement("canvas");
      output.width = region.w;
      output.height = region.h;
      output
        .getContext("2d")
        .drawImage(
          canvas,
          region.x,
          region.y,
          region.w,
          region.h,
          0,
          0,
          region.w,
          region.h,
        );
      await publish(output, "Selection", job);
      if (job === sequence) dialog.close();
    } catch {
      if (job === sequence) {
        delete save.dataset.writing;
        save.disabled = false;
        document.getElementById("crop-size").textContent =
          "Could not save this area. Try again.";
      }
    }
  };

  async function capture(mode, target = desk) {
    if (busy) return;
    endWindowChoice();
    const job = ++sequence;
    lock(true);
    let cropping = false;
    try {
      const shot = await snapshot(target);
      if (job !== sequence) return;
      if (mode === "selection") {
        canvas.width = shot.width;
        canvas.height = shot.height;
        canvas.getContext("2d").drawImage(shot, 0, 0);
        selection = {
          x: Math.floor(canvas.width * 0.15),
          y: Math.floor(canvas.height * 0.15),
          w: Math.max(1, Math.floor(canvas.width * 0.7)),
          h: Math.max(1, Math.floor(canvas.height * 0.7)),
        };
        dialog.showModal();
        paintSelection();
        surface.focus();
        cropping = true;
        status.textContent = "Drag across the desktop to choose a selection.";
      } else {
        await publish(
          shot,
          mode === "window"
            ? target.id === "basket"
              ? "Basket"
              : "Preview"
            : "Desktop",
          job,
        );
      }
    } catch {
      if (job === sequence)
        status.textContent =
          "Could not render this capture. Try again or open an image.";
    } finally {
      if (job === sequence && !cropping) release();
    }
  }
  function cancelChoice() {
    endWindowChoice();
    status.textContent = "Window capture cancelled.";
    windowButton.focus({ preventScroll: true });
  }
  function chooseWindow() {
    if (choosingWindow) {
      cancelChoice();
      return;
    }
    choosingWindow = true;
    cancelWindow.hidden = false;
    status.textContent = "Pick the window you want to capture.";
    for (const target of desk.querySelectorAll(".window:not([hidden])")) {
      const pick = document.createElement("button");
      const label = document.createElement("span");
      pick.type = "button";
      pick.className = "window-picker";
      label.textContent =
        target.id === "basket" ? "Capture Basket" : "Capture Preview";
      pick.append(label);
      pick.onclick = () => {
        status.textContent = "";
        windowButton.focus({ preventScroll: true });
        capture("window", target);
      };
      target.append(pick);
    }
    desk.querySelector(".window-picker")?.focus({ preventScroll: true });
  }
  cancelWindow.onclick = cancelChoice;
  document.addEventListener("keydown", (event) => {
    if (choosingWindow && event.key === "Escape") {
      event.preventDefault();
      cancelChoice();
    }
  });
  for (const button of buttons)
    button.onclick = () =>
      button === windowButton ? chooseWindow() : capture(button.dataset.mode);
})();
