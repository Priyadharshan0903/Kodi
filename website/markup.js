"use strict";
(() => {
  const $ = (id) => document.getElementById(id);
  const dialog = $("viewer"),
    image = $("full-image"),
    canvas = $("ink");
  const tools = $("ink-tools"),
    start = $("mark"),
    undo = $("ink-undo"),
    save = $("ink-save");
  let strokes = [],
    active = null,
    revision = 0;
  function redraw() {
    const g = canvas.getContext("2d");
    g.clearRect(0, 0, canvas.width, canvas.height);
    g.drawImage(image, 0, 0, canvas.width, canvas.height);
    g.lineCap = g.lineJoin = "round";
    g.lineWidth = Math.max(2, Math.max(canvas.width, canvas.height) / 230);
    for (const stroke of strokes) {
      g.strokeStyle = g.fillStyle = stroke.color;
      g.beginPath();
      const first = stroke.points[0];
      if (stroke.points.length === 1) {
        g.arc(first.x, first.y, g.lineWidth / 2, 0, Math.PI * 2);
        g.fill();
        continue;
      }
      g.moveTo(first.x, first.y);
      for (let i = 1; i < stroke.points.length; i++)
        g.lineTo(stroke.points[i].x, stroke.points[i].y);
      g.stroke();
    }
    undo.disabled = save.disabled = !strokes.length;
  }
  function point(e) {
    const r = canvas.getBoundingClientRect();
    return {
      x: ((e.clientX - r.left) * canvas.width) / r.width,
      y: ((e.clientY - r.top) * canvas.height) / r.height,
    };
  }
  start.onclick = async () => {
    const job = ++revision;
    try {
      await image.decode();
      if (job !== revision || !dialog.open) return;
      canvas.width = image.naturalWidth;
      canvas.height = image.naturalHeight;
      strokes = [];
      redraw();
      image.hidden = start.hidden = true;
      canvas.hidden = tools.hidden = false;
      $("ink-status").textContent = "Draw on the image, then save a copy.";
    } catch {
      $("ink-status").textContent = "Could not open this image for markup.";
    }
  };
  canvas.onpointerdown = (e) => {
    if (active || e.button !== 0) return;
    e.preventDefault();
    canvas.setPointerCapture(e.pointerId);
    active = {
      id: e.pointerId,
      color: $("ink-color").value,
      points: [point(e)],
    };
    strokes.push(active);
    redraw();
  };
  canvas.onpointermove = (e) => {
    if (active?.id !== e.pointerId) return;
    const previous = active.points.at(-1),
      next = point(e),
      g = canvas.getContext("2d");
    active.points.push(next);
    g.strokeStyle = active.color;
    g.beginPath();
    g.moveTo(previous.x, previous.y);
    g.lineTo(next.x, next.y);
    g.stroke();
  };
  canvas.onpointerup = (e) => {
    if (active?.id === e.pointerId) {
      active.points.push(point(e));
      active = null;
      redraw();
    }
  };
  canvas.onpointercancel = () => {
    if (active) {
      active = null;
      strokes.pop();
      redraw();
    }
  };
  undo.onclick = () => {
    active = null;
    strokes.pop();
    redraw();
  };
  save.onclick = () => {
    const job = revision,
      name = $("viewer-name").textContent.replace(/\.[^.]+$/, "");
    save.disabled = true;
    canvas.toBlob((blob) => {
      if (job !== revision || !dialog.open) return;
      if (!blob) {
        $("ink-status").textContent = "Could not save this copy.";
        save.disabled = false;
        return;
      }
      $("demo").dispatchEvent(
        new CustomEvent("kodi:captured", {
          detail: new File([blob], name + " (marked up).png", {
            type: "image/png",
          }),
        }),
      );
      dialog.close();
    }, "image/png");
  };
  dialog.addEventListener("close", () => {
    revision++;
    active = null;
    strokes = [];
    canvas.width = canvas.height = 1;
    image.hidden = start.hidden = false;
    canvas.hidden = tools.hidden = true;
    $("ink-status").textContent = "";
  });
})();
