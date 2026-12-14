"use strict";
(() => {
  const $ = (id) => document.getElementById(id);
  const desk = $("demo"),
    line = $("line-items"),
    kept = $("kept"),
    basket = $("basket");
  const records = new Map(),
    saved = new Set(),
    removed = [];
  const maxBytes = 128 * 1024 * 1024;
  let bytes = 0,
    selected = null,
    dragged = null,
    serial = 0;
  const status = (message) => {
    $("status").textContent = message;
  };
  const reveal = () => desk.dispatchEvent(new Event("kodi:reveal"));

  function counts() {
    const count = line.children.length;
    $("line-count").textContent = count + (count === 1 ? " image" : " images");
    $("empty-line").hidden = count !== 0;
    $("basket-empty").hidden = saved.size !== 0;
    $("basket-count").textContent = saved.size;
    $("undo").hidden = removed.length === 0;
    desk.dispatchEvent(new Event("kodi:linechange"));
  }
  function select(id) {
    const rec = records.get(id);
    selected = rec?.id ?? null;
    $("preview").hidden = !rec;
    $("trash").disabled = !rec || !rec.figure.isConnected;
    $("keep").disabled = !rec || saved.has(id);
    $("keep").textContent = saved.has(id)
      ? "Kept in basket"
      : "Keep selected image ＋";
    if (!rec) return;
    for (const record of records.values())
      record.open.setAttribute("aria-pressed", String(record === rec));
    $("preview-image").src = rec.url;
    $("preview-image").alt = rec.name;
    $("filename").textContent = rec.name;
    $("dimensions").textContent = rec.width + " × " + rec.height;
    $("share-image").hidden =
      !navigator.canShare ||
      !rec.file ||
      !navigator.canShare({ files: [rec.file] });
  }
  function retain(id) {
    const rec = records.get(id);
    if (!rec || saved.has(id)) return;
    saved.add(id);
    const button = document.createElement("button"),
      image = document.createElement("img");
    image.src = rec.url;
    image.alt = rec.name;
    button.type = "button";
    button.title = rec.name;
    button.append(image);
    button.onclick = () => select(id);
    kept.prepend(button);
    select(id);
    counts();
    status(rec.name + " kept in the basket.");
  }
  function remove(id) {
    const rec = records.get(id);
    if (!rec || !rec.figure.isConnected) return;
    rec.figure.remove();
    removed.push(id);
    // Retain the last undo operations; release discarded files once no basket item uses them.
    if (removed.length > 10) {
      const oldest = removed.shift(),
        discarded = records.get(oldest);
      if (!saved.has(oldest)) {
        records.delete(oldest);
        if (discarded.file) {
          URL.revokeObjectURL(discarded.url);
          bytes -= discarded.file.size;
        }
      }
    }
    if (selected === id)
      select(line.firstElementChild?.dataset.id ?? [...saved][0]);
    counts();
    $("undo").focus({ preventScroll: true });
    status(rec.name + " removed from the line.");
  }
  $("undo").onclick = () => {
    const id = removed.pop(),
      rec = records.get(id);
    if (!rec) return;
    line.prepend(rec.figure);
    select(id);
    counts();
    reveal();
    rec.open.focus({ preventScroll: true });
    status(rec.name + " restored.");
  };
  function add({ url, name, width, height, file = null }, activate = true) {
    const id = String(++serial),
      figure = document.createElement("figure"),
      open = document.createElement("button"),
      image = document.createElement("img");
    const clip = document.createElement("i"),
      cross = document.createElement("button"),
      caption = document.createElement("figcaption");
    figure.className = "line-item";
    figure.dataset.id = id;
    figure.style.setProperty("--aspect", width / height);
    clip.className = "clip";
    clip.setAttribute("aria-hidden", "true");
    open.className = "shot";
    open.type = "button";
    open.draggable = true;
    open.setAttribute("aria-label", "Open " + name);
    image.src = url;
    image.alt = name;
    image.draggable = false;
    open.append(image);
    caption.textContent = name.replace(/\.[^.]+$/, "") || name;
    cross.type = "button";
    cross.className = "remove";
    cross.textContent = "×";
    cross.setAttribute("aria-label", "Remove " + name + " from line");
    figure.append(clip, open, cross, caption);
    line.prepend(figure);
    const rec = { id, url, name, width, height, file, figure, open };
    records.set(id, rec);
    open.onclick = () => {
      select(id);
      status(name + " opened in Preview.");
    };
    let hold;
    open.onpointerdown = (e) => {
      if (e.button !== 0) return;
      hold = setTimeout(() => {
        select(id);
        enlarge();
        $("mark").click();
      }, 600);
    };
    for (const name of ["pointerup", "pointerleave", "pointercancel"])
      open.addEventListener(name, () => clearTimeout(hold));
    open.ondblclick = () => {
      if ($("viewer").open) return;
      select(id);
      enlarge();
    };
    cross.onclick = () => remove(id);
    open.ondragstart = (event) => {
      clearTimeout(hold);
      if (!event.dataTransfer) return;
      dragged = id;
      desk.dataset.dragging = "true";
      event.dataTransfer.setData("application/x-kodi-image", id);
      event.dataTransfer.setData(
        "DownloadURL",
        (file?.type || (url.endsWith(".jpg") ? "image/jpeg" : "image/png")) +
          ":" +
          name +
          ":" +
          new URL(url, document.baseURI).href,
      );
      event.dataTransfer.effectAllowed = "copy";
    };
    open.ondragend = () => {
      dragged = null;
      delete desk.dataset.dragging;
      basket.classList.remove("drag-over");
    };
    counts();
    if (activate) {
      select(id);
      reveal();
      line.scrollLeft = 0;
    }
    return id;
  }
  // Start with working image files that can be copied and saved like imported files.
  add(
    {
      url: "assets/shot-boarding.png",
      name: "Boarding pass.png",
      width: 960,
      height: 640,
    },
    false,
  );
  add(
    {
      url: "assets/shot-weather.png",
      name: "Weather.png",
      width: 960,
      height: 640,
    },
    false,
  );
  select(
    add(
      {
        url: "assets/shot-kolam.png",
        name: "Kolam.png",
        width: 960,
        height: 640,
      },
      false,
    ),
  );
  function enlarge() {
    const rec = records.get(selected);
    if (!rec) return;
    $("full-image").src = rec.url;
    $("full-image").alt = rec.name;
    $("viewer-name").textContent = rec.name;
    $("viewer").showModal();
  }
  document.addEventListener("keydown", (event) => {
    if (
      event.key !== " " || event.defaultPrevented || event.isComposing ||
      event.altKey || event.ctrlKey || event.metaKey || event.shiftKey ||
      document.querySelector("dialog[open], .window-picker") ||
      $("line").inert || dragged
    ) return;

    const shot = line.querySelector(".shot:hover");
    if (!shot) return;
    // Keep Space available to the search field and to other focused controls.
    const focus = document.activeElement;
    if (focus !== document.body && !focus.matches("#line-items .shot")) return;
    event.preventDefault();
    if (!event.repeat) {
      select(shot.closest(".line-item").dataset.id);
      enlarge();
    }
  });
  $("preview-zoom").onclick = enlarge;
  $("enlarge").onclick = enlarge;
  $("keep").onclick = () => retain(selected);
  $("trash").onclick = () => remove(selected);
  $("trash").ondragover = (event) => {
    if (dragged) event.preventDefault();
  };
  $("trash").ondrop = (event) => {
    if (
      !dragged ||
      event.dataTransfer.getData("application/x-kodi-image") !== dragged
    )
      return;
    event.preventDefault();
    event.stopPropagation();
    remove(dragged);
    dragged = null;
    delete desk.dataset.dragging;
  };
  $("save-image").onclick = () => {
    const rec = records.get(selected);
    if (!rec) return;
    const link = document.createElement("a");
    link.href = rec.url;
    link.download = rec.name;
    document.body.append(link);
    link.click();
    link.remove();
    status("Saving " + rec.name + ".");
  };
  $("share-image").onclick = async () => {
    const rec = records.get(selected);
    if (!rec?.file) return;
    try {
      await navigator.share({ files: [rec.file] });
    } catch (e) {
      if (e.name !== "AbortError")
        status("Sharing is unavailable. Use Save file.");
    }
  };
  async function pngBlob(rec) {
    if (rec.file?.type === "image/png") return rec.file;
    const img = new Image();
    img.src = rec.url;
    await img.decode();
    const canvas = document.createElement("canvas");
    canvas.width = rec.width;
    canvas.height = rec.height;
    canvas.getContext("2d").drawImage(img, 0, 0);
    return new Promise((resolve, reject) =>
      canvas.toBlob(
        (blob) =>
          blob ? resolve(blob) : reject(new Error("PNG conversion failed")),
        "image/png",
      ),
    );
  }
  $("copy-image").onclick = async () => {
    const rec = records.get(selected);
    if (!rec) return;
    if (!navigator.clipboard?.write || !window.ClipboardItem) {
      status("Image copying is unavailable in this browser. Use Save file.");
      return;
    }
    try {
      await navigator.clipboard.write([
        new ClipboardItem({ "image/png": pngBlob(rec) }),
      ]);
      status(rec.name + " copied as an image.");
    } catch {
      status(
        "Clipboard access was declined or the image could not be copied. Use Save file.",
      );
    }
  };
  for (const button of document.querySelectorAll("[data-import]"))
    button.onclick = () => $("import-files").click();
  const accepted = /^image\/(png|jpeg|webp|gif|avif|bmp)$/i;
  async function addFile(file) {
    if (!accepted.test(file.type))
      throw new Error("Choose a PNG, JPEG, WebP, GIF, AVIF, or BMP image.");
    if (
      file.size > 40 * 1024 * 1024 ||
      bytes + file.size > maxBytes ||
      records.size >= 100
    )
      throw new Error(
        "This session is full or the image is too large. Save your work and open a fresh tab for more images.",
      );
    bytes += file.size;
    const url = URL.createObjectURL(file);
    try {
      const img = new Image();
      img.src = url;
      await img.decode();
      if (!img.naturalWidth || img.naturalWidth * img.naturalHeight > 40000000)
        throw new Error("Choose an image under 40 megapixels.");
      add({
        url,
        file,
        name: file.name,
        width: img.naturalWidth,
        height: img.naturalHeight,
      });
    } catch (e) {
      bytes -= file.size;
      URL.revokeObjectURL(url);
      throw e;
    }
  }
  let queue = Promise.resolve();
  function importFiles(files) {
    const batch = Array.from(files);
    queue = queue.then(async () => {
      let added = 0,
        error = "";
      for (const file of batch) {
        try {
          await addFile(file);
          added++;
        } catch (e) {
          error =
            e.name === "EncodingError"
              ? "Could not decode this image."
              : e.message;
        }
      }
      status(
        (added
          ? added +
            (added === 1 ? " image" : " images") +
            " added to your line. "
          : "") + error,
      );
    });
    return queue;
  }
  $("import-files").onchange = (event) => {
    const files = Array.from(event.target.files);
    event.target.value = "";
    if (files.length) importFiles(files);
  };
  desk.addEventListener("kodi:captured", (event) =>
    importFiles([event.detail]),
  );
  function external(event) {
    return Array.from(event.dataTransfer?.types || []).includes("Files");
  }
  document.addEventListener("paste", (event) => {
    if (document.querySelector("dialog[open]")) return;
    const files = Array.from(event.clipboardData?.files || []).filter((file) =>
      accepted.test(file.type),
    );
    if (files.length) {
      event.preventDefault();
      importFiles(files);
    }
  });
  desk.ondragover = (event) => {
    if (external(event)) {
      event.preventDefault();
      desk.classList.add("drop-files");
    }
  };
  desk.ondragleave = (event) => {
    if (!desk.contains(event.relatedTarget))
      desk.classList.remove("drop-files");
  };
  desk.ondrop = (event) => {
    event.preventDefault();
    desk.classList.remove("drop-files");
    if (external(event)) importFiles(event.dataTransfer.files);
  };
  basket.ondragover = (event) => {
    if (dragged) {
      event.preventDefault();
      basket.classList.add("drag-over");
    }
  };
  basket.ondragleave = (event) => {
    if (!basket.contains(event.relatedTarget))
      basket.classList.remove("drag-over");
  };
  basket.ondrop = (event) => {
    basket.classList.remove("drag-over");
    if (
      !dragged ||
      event.dataTransfer.getData("application/x-kodi-image") !== dragged
    )
      return;
    event.preventDefault();
    event.stopPropagation();
    retain(dragged);
  };
})();
