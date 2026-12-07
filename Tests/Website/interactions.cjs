const assert = require("node:assert/strict");
const { readFileSync } = require("node:fs");
const { resolve } = require("node:path");
const { test } = require("node:test");
const { JSDOM } = require(process.env.JSDOM_MODULE || "jsdom");
const site = resolve(__dirname, "../../website");
const html = readFileSync(resolve(site, "index.html"), "utf8");
const settle = () => new Promise((resolve) => setImmediate(resolve));

function setup(t) {
  const dom = new JSDOM(html, {
    url: "https://example.test/Kodi/",
    runScripts: "outside-only",
    pretendToBeVisual: true,
  });
  const w = dom.window,
    d = w.document,
    $ = (s) => d.querySelector(s);
  t.after(() => w.close());
  const urls = new Map(),
    draws = [],
    captures = [],
    targets = [],
    downloads = [];
  let serial = 0;
  w.URL.createObjectURL = (file) => {
    const url = "blob:https://example.test/" + ++serial;
    urls.set(url, file);
    return url;
  };
  w.URL.revokeObjectURL = (url) => urls.delete(url);
  w.Image = class {
    naturalWidth = 320;
    naturalHeight = 200;
    async decode() {
      if (urls.get(this.src)?.name === "broken.png")
        throw new w.DOMException("Bad pixels", "EncodingError");
    }
  };
  w.HTMLImageElement.prototype.decode = async () => {};
  for (const [key, value] of Object.entries({
    naturalWidth: 320,
    naturalHeight: 200,
  }))
    Object.defineProperty(w.HTMLImageElement.prototype, key, {
      get: () => value,
    });
  w.HTMLDialogElement.prototype.showModal = function () {
    this.open = true;
  };
  w.HTMLDialogElement.prototype.close = function () {
    this.open = false;
    this.dispatchEvent(new w.Event("close"));
  };
  w.HTMLAnchorElement.prototype.click = function () {
    downloads.push([this.download, this.href]);
  };
  w.HTMLElement.prototype.setPointerCapture = () => {};
  w.HTMLCanvasElement.prototype.getContext = () => ({
    drawImage(...args) {
      draws.push(args);
    },
    clearRect() {},
    beginPath() {},
    arc() {},
    fill() {},
    stroke() {},
    moveTo() {},
    lineTo() {},
  });
  w.HTMLCanvasElement.prototype.toBlob = function (done, type) {
    done(new w.Blob(["test image"], { type }));
  };
  Object.defineProperty(w.navigator, "mediaDevices", {
    get() {
      assert.fail("A workspace capture accessed the device API");
    },
  });
  const rect = (width, height) => ({
    x: 0,
    y: 0,
    top: 0,
    left: 0,
    bottom: height,
    right: width,
    width,
    height,
  });
  $("#demo").getBoundingClientRect = () => rect(1000, 800);
  $("#preview").getBoundingClientRect = () => rect(260, 200);
  $("#basket").getBoundingClientRect = () => rect(200, 140);
  $("#crop-surface").getBoundingClientRect = () => rect(500, 400);
  w.html2canvas = async (target, options) => {
    targets.push(target.id);
    const canvas = d.createElement("canvas"),
      bounds = target.getBoundingClientRect();
    canvas.width = bounds.width * options.scale;
    canvas.height = bounds.height * options.scale;
    return canvas;
  };
  $("#demo").addEventListener("kodi:captured", (event) =>
    captures.push(event.detail),
  );
  for (const tag of d.querySelectorAll("script[src]"))
    w.eval(readFileSync(resolve(site, tag.getAttribute("src")), "utf8"));
  function event(subject, type, props = {}) {
    const el = typeof subject === "string" ? $(subject) : subject;
    const e = new w.Event(type, { bubbles: true, cancelable: true });
    Object.assign(e, props);
    el.dispatchEvent(e);
    return e;
  }
  const file = (name, type = "image/png") =>
    new w.File(["sample"], name, { type });
  async function drop(files) {
    event("#demo", "drop", { dataTransfer: { types: ["Files"], files } });
    await settle();
  }
  function drag(subject, target) {
    const entries = new Map(),
      dataTransfer = {
        setData: (k, v) => entries.set(k, v),
        getData: (k) => entries.get(k),
      };
    event(subject, "dragstart", { dataTransfer });
    event(target, "drop", { dataTransfer });
    event(subject, "dragend", { dataTransfer });
  }
  return {
    w,
    d,
    $,
    file,
    event,
    drop,
    drag,
    urls,
    draws,
    captures,
    targets,
    downloads,
  };
}

test("local files retain their identity through Preview, clipboard, download and share", async (t) => {
  const { w, $, file, drop, urls, downloads } = setup(t);
  let copied, shared;
  w.navigator.clipboard = {
    write: async (items) => {
      copied = await items[0].formats["image/png"];
    },
  };
  w.ClipboardItem = class {
    constructor(formats) {
      this.formats = formats;
    }
  };
  w.navigator.canShare = () => true;
  w.navigator.share = async (data) => {
    shared = data.files[0];
  };
  const first = file("one.jpg", "image/jpeg"),
    second = file("<weekend>.png");
  await drop([first, second]);
  assert.equal($("#line-count").textContent, "5 images");
  assert.equal($("#filename").textContent, second.name);
  const url = $("#preview-image").src;
  assert.equal(urls.get(url), second);
  $("#save-image").click();
  assert.deepEqual(downloads, [[second.name, url]]);
  $("#copy-image").click();
  $("#share-image").click();
  await settle();
  assert.equal(copied, second);
  assert.equal(shared, second);
  assert.equal($("#line").inert, false);
});

test("import picker, unsupported files, failed decode and image-only paste", async (t) => {
  const { w, d, $, urls, event, file } = setup(t);
  Object.defineProperty($("#import-files"), "files", {
    value: [
      file("fine.jpg", "image/jpeg"),
      file("broken.png"),
      file("notes.txt", "text/plain"),
    ],
  });
  event("#import-files", "change");
  await settle();
  assert.equal($("#filename").textContent, "fine.jpg");
  assert.equal(urls.size, 1);
  assert.equal(
    event(d, "paste", {
      clipboardData: {
        files: [],
        getData() {
          assert.fail("read text");
        },
      },
    }).defaultPrevented,
    false,
  );
  event(d, "paste", { clipboardData: { files: [file("paste.png")] } });
  await settle();
  assert.equal($("#filename").textContent, "paste.png");
  $("#copy-image").click();
  assert.match($("#status").textContent, /Use Save file/);
  $("#enlarge").click();
  assert.equal($("#viewer").open, true);
  event(d, "paste", {
    clipboardData: {
      files: [new w.File(["x"], "hidden.png", { type: "image/png" })],
    },
  });
  await settle();
  assert.equal($("#filename").textContent, "paste.png");
});

test("drag to basket or remove, then undo without losing the basket copy", (t) => {
  const { $, drag } = setup(t);
  const shot = $("#line-items .shot");
  drag(shot, "#basket");
  assert.equal($("#basket-count").textContent, "1");
  drag(shot, "#trash");
  assert.equal($("#line-count").textContent, "2 images");
  $("#kept button").click();
  assert.equal($("#filename").textContent, "Low tide.jpg");
  assert.equal($("#trash").disabled, true);
  $("#undo").click();
  assert.equal($("#line-count").textContent, "3 images");
  assert.equal($("#trash").disabled, false);
});

test("menu, clothesline reveal, presets, custom attachment and build commands", async (t) => {
  const { w, $, event } = setup(t);
  assert.equal($("#line").inert, false);
  $("#handle").click();
  assert.equal($("#line").inert, true);
  $("#handle").click();
  event("#demo", "keydown", { key: "Escape" });
  assert.equal($("#line").inert, true);
  $(".menubar").getBoundingClientRect = () => ({ left: 0, width: 1200 });
  const move = (x) =>
    event(".menubar", "pointermove", { pointerType: "mouse", clientX: x });
  move(600);
  move(650);
  await new Promise((r) => setTimeout(r, 330));
  assert.equal($("#line").inert, true);
  $("#hover-width").value = "150";
  event("#hover-width", "input");
  assert.equal($('output[for="hover-width"]').value, "150%");
  move(650);
  await new Promise((r) => setTimeout(r, 330));
  assert.equal($("#line").inert, false);
  $("#handle").click();
  assert.equal($("#line").inert, true);
  $('#presets [data-look="original"]').click();
  assert.equal($("#demo").dataset.frame, "paper");
  $("#clip").value = "binder";
  event("#clip", "change");
  assert.equal($("#demo").dataset.clip, "binder");
  let copied;
  w.navigator.clipboard = {
    writeText: async (text) => {
      copied = text;
    },
  };
  $("#copy-commands").click();
  await settle();
  assert.equal(copied, $("#commands").textContent);
});

test("Screen renders only the workspace, prevents overlapping exports, and adds a PNG", async (t) => {
  const { $, targets, captures, urls } = setup(t);
  $('[data-mode="screen"]').click();
  $('[data-mode="screen"]').click();
  await settle();
  assert.deepEqual(targets, ["demo"]);
  assert.equal(captures.length, 1);
  assert.equal(captures[0].type, "image/png");
  assert.match(captures[0].name, /^Desktop .*\.png$/);
  assert.equal(urls.get($("#preview-image").src), captures[0]);
});

test("Window captures the chosen live window and supports cancellation", async (t) => {
  const { $, event, targets, captures } = setup(t);
  for (const id of ["basket", "preview"]) {
    $('[data-mode="window"]').click();
    assert.ok($("#" + id + " .window-picker"));
    $("#" + id + " .window-picker").click();
    await settle();
    assert.equal($(".window-picker"), null);
  }
  assert.deepEqual(targets, ["basket", "preview"]);
  assert.match(captures[0].name, /^Basket /);
  $('[data-mode="window"]').click();
  event("#demo", "keydown", { key: "Escape" });
  assert.equal($(".window-picker"), null);
  assert.equal(captures.length, 2);
});

test("Selection maps reverse drags into source pixels and supports keyboard adjustment", async (t) => {
  const { $, w, draws, captures, event } = setup(t);
  $('[data-mode="selection"]').click();
  await settle();
  assert.equal($("#crop-dialog").open, true);
  const surface = $("#crop-surface");
  const p = (x, y) => ({
    button: 0,
    pointerId: 4,
    clientX: x,
    clientY: y,
    preventDefault() {},
  });
  surface.onpointerdown(p(400, 300));
  surface.onpointerup(p(100, 80));
  assert.equal($("#crop-size").textContent, "600 × 440 pixels");
  event(surface, "keydown", { key: "ArrowRight" });
  event(surface, "keydown", { key: "ArrowDown", shiftKey: true });
  event(surface, "keydown", { key: "Enter" });
  await settle();
  assert.deepEqual(draws.at(-1).slice(1), [210, 160, 600, 448, 0, 0, 600, 448]);
  assert.match(captures[0].name, /^Selection /);
  assert.equal($("#crop-dialog").open, false);
  $('[data-mode="selection"]').click();
  await settle();
  $("#crop-dialog [data-close]").click();
  await settle();
  assert.equal(captures.length, 1);
  assert.equal($('[data-mode="screen"]').disabled, false);
});

test("render failure and leaving the page recover without publishing stale files", async (t) => {
  const { w, $, captures } = setup(t);
  let finish;
  w.html2canvas = async () => {
    throw Error("unavailable");
  };
  $('[data-mode="screen"]').click();
  await settle();
  assert.match($("#status").textContent, /Try again/);
  w.html2canvas = () =>
    new Promise((resolve) => {
      finish = resolve;
    });
  $('[data-mode="screen"]').click();
  w.dispatchEvent(new w.Event("pagehide"));
  finish(w.document.createElement("canvas"));
  await settle();
  assert.equal(captures.length, 0);
  assert.equal($('[data-mode="screen"]').disabled, false);
});

test("markup undo and save create a separate PNG", async (t) => {
  const { $, drop, file, captures } = setup(t);
  await drop([file("original.png")]);
  $("#enlarge").click();
  $("#mark").click();
  await settle();
  const ink = $("#ink");
  ink.getBoundingClientRect = () => ({
    left: 0,
    top: 0,
    width: 320,
    height: 200,
  });
  const p = {
    pointerId: 1,
    button: 0,
    clientX: 42,
    clientY: 70,
    preventDefault() {},
  };
  ink.onpointerdown(p);
  ink.onpointerup(p);
  $("#ink-undo").click();
  assert.equal($("#ink-save").disabled, true);
  ink.onpointerdown(p);
  ink.onpointerup(p);
  $("#ink-save").click();
  await settle();
  assert.equal(captures[0].name, "original (marked up).png");
  assert.equal($("#line-count").textContent, "5 images");
  assert.equal($("#viewer").open, false);
});

test("long lines can jump directly to a shot and optionally reverse horizontal wheel gestures", async (t) => {
  const { $, w, file, drop, event } = setup(t);
  const line = $("#line-items"),
    jump = $("#browse-line");
  Object.defineProperties(line, {
    clientWidth: { value: 300 },
    scrollWidth: { value: 1200, configurable: true },
  });
  await drop([file("one.png"), file("two.png")]);
  await new Promise((r) => w.requestAnimationFrame(r));
  assert.equal(jump.hidden, false);
  assert.match(jump.options[1].textContent, /two.png/);
  const card = line.lastElementChild;
  Object.defineProperty(card, "offsetLeft", { value: 950 });
  jump.selectedIndex = jump.options.length - 1;
  event(jump, "change");
  assert.equal(line.scrollLeft, 800);
  assert.equal(w.document.activeElement, card.querySelector(".shot"));
  const wheel = (dx, dy, props = {}) =>
    event(line, "wheel", { deltaX: dx, deltaY: dy, ...props });
  assert.equal(wheel(35, 0).defaultPrevented, false);
  $("#reverse-scroll").click();
  assert.equal(wheel(35, 0).defaultPrevented, true);
  assert.equal(line.scrollLeft, 765);
  assert.equal(wheel(0, 40).defaultPrevented, false);
  assert.equal(wheel(35, 0, { ctrlKey: true }).defaultPrevented, false);
  Object.defineProperty(line, "scrollWidth", { value: 300 });
  while (line.firstChild) line.querySelector(".remove").click();
  await new Promise((r) => w.requestAnimationFrame(r));
  assert.equal(jump.hidden, true);
  assert.equal(jump.options.length, 1);
  assert.equal($("#empty-line").hidden, false);
});
test("custom edits preserve preset geometry, filenames, motion and independent auto-hide", (t) => {
  const { $, event } = setup(t);
  $('#presets [data-look="gallery"]').click();
  $("#autohide").checked = false;
  $("#clip").value = "tab";
  event("#clip", "change");
  assert.equal($("#demo").dataset.preset, "custom");
  assert.equal($("#demo").dataset.names, "true");
  assert.equal($("#demo").dataset.rail, "none");
  assert.equal($("#demo").style.getPropertyValue("--height"), "154");
  assert.equal($("#custom-look").hidden, false);
  $("#clip").value = "none";
  event("#clip", "change");
  assert.equal(
    $('#presets [data-look="gallery"]').getAttribute("aria-pressed"),
    "true",
  );
  $('#presets [data-look="original"]').click();
  $("#clip").value = "tab";
  event("#clip", "change");
  assert.equal($("#demo").dataset.frame, "paper");
  assert.equal($("#demo").dataset.sway, "true");
  $("#height").value = "200";
  event("#height", "input");
  assert.equal($("#demo").style.getPropertyValue("--height"), "200");
  assert.equal($("#autohide").checked, false);
});

test("desktop Appearance edits the live line in place with progressive disclosure", async (t) => {
  const { d, $, event, w } = setup(t);
  const panel = $("#desktop-appearance");
  const ids = Array.from(d.querySelectorAll("[id]"), (el) => el.id);
  assert.equal(new Set(ids).size, ids.length);
  const gear = $('.menubar [aria-controls="desktop-appearance"]');
  assert.equal($("#demo").contains($("#presets")), true);
  assert.equal($("#customize").open, false);
  gear.click();
  assert.equal(panel.hidden, false);
  assert.equal(w.location.hash, "");
  assert.equal($("#line").inert, false);
  assert.equal(d.activeElement, $("#close-appearance"));
  event(".menubar", "pointerleave", { pointerType: "mouse" });
  await new Promise((r) => setTimeout(r, 750));
  assert.equal($("#line").inert, false);
  $('#presets [data-look="original"]').click();
  $("#customize summary").click();
  $("#clip").value = "binder";
  event("#clip", "change");
  $("#paper-width").value = "9";
  event("#paper-width", "input");
  assert.equal($("#demo").dataset.clip, "binder");
  assert.equal($("#demo").style.getPropertyValue("--paper-width"), "9");
  assert.equal($("#clip").value, "binder");
  assert.equal($('output[for="paper-width"]').value, "9 pt");
  assert.equal($("#custom-look").hidden, false);
  $("#autohide").click();
  assert.equal($("#autohide").checked, false);
  $("#handle").click();
  assert.equal($("#line").inert, true);
  assert.equal(panel.hidden, false);
  $("#handle").click();
  event("#clip", "keydown", { key: "Escape" });
  assert.equal(panel.hidden, true);
  assert.equal($("#line").inert, false);
  assert.equal(d.activeElement, gear);
  $('#presets [data-look="gallery"]').click();
  $("#autohide").click();
  $('.menubar [aria-controls="desktop-appearance"]').click();
  assert.equal($("#autohide").checked, true);
  assert.equal($("#clip-scale").closest("label").hidden, true);
  assert.equal(
    $('#presets [data-look="gallery"]').getAttribute("aria-pressed"),
    "true",
  );
});

test("the desktop menu works with an empty line and hands control back to capture", async (t) => {
  const { $, targets } = setup(t);
  while ($("#line-items .remove")) $("#line-items .remove").click();
  $('.menubar [aria-controls="desktop-appearance"]').click();
  assert.equal($("#empty-line").hidden, false);
  assert.equal($("#desktop-appearance").hidden, false);
  $('[data-mode="window"]').click();
  assert.equal($("#desktop-appearance").hidden, true);
  $("#basket .window-picker").click();
  await settle();
  assert.deepEqual(targets, ["basket"]);
  assert.equal($("#line-count").textContent, "1 image");
});
