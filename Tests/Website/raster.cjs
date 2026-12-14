const assert = require("node:assert/strict");
const { test } = require("node:test");
const { chromium } = require("playwright-core");

test("Space previews the first hovered shot before any click", async (t) => {
  const browser = await chromium.launch({
    channel: "chrome",
    executablePath: process.env.CHROME_PATH || undefined,
  });
  t.after(() => browser.close());
  const page = await browser.newPage({ viewport: { width: 1200, height: 800 } });
  await page.goto(process.env.KODI_PREVIEW_URL || "http://127.0.0.1:8743/");
  const shots = page.locator("#line-items .shot");
  const viewer = page.locator("#viewer");
  await shots.nth(1).hover();
  await page.keyboard.press("Space");
  await viewer.waitFor({ state: "visible" });
  assert.equal(await page.locator("#viewer-name").textContent(), "Weather.png");
  await page.keyboard.press("Space");
  await viewer.waitFor({ state: "hidden" });

  await shots.first().click();
  await shots.nth(2).hover();
  await page.keyboard.press("Space");
  await viewer.waitFor({ state: "visible" });
  assert.equal(await page.locator("#viewer-name").textContent(), "Boarding pass.png");
  await page.keyboard.press("Escape");
  await page.locator("#find").focus();
  await page.keyboard.press("Space");
  assert.equal(await page.locator("#find").inputValue(), " ");
  assert.equal(await viewer.isVisible(), false);
});

// Run against the Pages preview with its production renderer and real PNG encoder.
test("exports workspace, Preview and crop pixels in Chrome", async (t) => {
  const browser = await chromium.launch({
    channel: "chrome",
    executablePath: process.env.CHROME_PATH || undefined,
  });
  t.after(() => browser.close());
  const page = await browser.newPage({
    viewport: { width: 1200, height: 800 },
    deviceScaleFactor: 1,
  });
  await page.goto(process.env.KODI_PREVIEW_URL || "http://127.0.0.1:8743/");
  await page.evaluate(async () => {
    await document.fonts.ready;
    const probe = document.createElement("div");
    probe.style.cssText =
      "position:absolute;left:24px;top:52px;width:40px;height:40px;background:#7047aa;z-index:10";
    document.querySelector("#demo").append(probe);
    window.captures = [];
    document
      .querySelector("#demo")
      .addEventListener("kodi:captured", (event) =>
        window.captures.push(event.detail),
      );
  });
  async function pixels(index, x, y) {
    await page.waitForFunction(
      (count) => window.captures.length > count,
      index,
    );
    return page.evaluate(
      async ([i, x, y]) => {
        const bitmap = await createImageBitmap(window.captures[i]);
        const canvas = document.createElement("canvas");
        canvas.width = bitmap.width;
        canvas.height = bitmap.height;
        const g = canvas.getContext("2d");
        g.drawImage(bitmap, 0, 0);
        const result = {
          width: bitmap.width,
          height: bitmap.height,
          rgba: Array.from(g.getImageData(x, y, 1, 1).data),
        };
        bitmap.close();
        return result;
      },
      [index, x, y],
    );
  }
  await page.click('[data-mode="screen"]');
  assert.deepEqual(await pixels(0, 44, 72), {
    width: 1200,
    height: 800,
    rgba: [112, 71, 170, 255],
  });
  await page.waitForFunction(() =>
    document.querySelector("#filename").textContent.startsWith("Desktop "),
  );
  // Replace Preview with a known, real image, then check its colour in the exported window.
  await page.evaluate(async () => {
    const tile = document.createElement("canvas");
    tile.width = tile.height = 64;
    const g = tile.getContext("2d");
    g.fillStyle = "#d7477e";
    g.fillRect(0, 0, 64, 64);
    const file = new File(
      [await new Promise((done) => tile.toBlob(done))],
      "tile.png",
      { type: "image/png" },
    );
    const transfer = new DataTransfer();
    transfer.items.add(file);
    const input = document.querySelector("#import-files");
    input.files = transfer.files;
    input.dispatchEvent(new Event("change"));
  });
  await page.waitForFunction(
    () => document.querySelector("#filename").textContent === "tile.png",
  );
  await page.click('[data-mode="window"]');
  await page.click("#preview .window-picker");
  const windowShot = await pixels(1, 132, 100);
  assert.ok(windowShot.width < 400 && windowShot.height < 400);
  assert.deepEqual(windowShot.rgba, [215, 71, 126, 255]);
  await page.waitForFunction(() =>
    document.querySelector("#filename").textContent.startsWith("Preview "),
  );
  await page.click('[data-mode="selection"]');
  const area = page.locator("#crop-surface");
  await area.waitFor({ state: "visible" });
  const rect = await area.boundingBox();
  const point = (x, y) => [
    rect.x + (x * rect.width) / 1200,
    rect.y + (y * rect.height) / 800,
  ];
  await page.mouse.move(...point(26, 54));
  await page.mouse.down();
  await page.mouse.move(...point(62, 90));
  await page.mouse.up();
  await page.click("#crop-save");
  const crop = await pixels(2, 15, 15);
  assert.ok(Math.abs(crop.width - 36) <= 2 && Math.abs(crop.height - 36) <= 2);
  assert.deepEqual(crop.rgba, [112, 71, 170, 255]);
});

test("first-screen clothesline centers fitting groups and keeps overflowing shots reachable", async (t) => {
  const browser = await chromium.launch({
    channel: "chrome",
    executablePath: process.env.CHROME_PATH || undefined,
  });
  t.after(() => browser.close());
  const page = await browser.newPage();
  await page.goto(
    process.env.KODI_PREVIEW_URL || "http://127.0.0.1:8743/#demo",
  );
  for (const width of [320, 390, 768, 1728]) {
    await page.setViewportSize({ width, height: 900 });
    await page.click('.menubar [aria-controls="desktop-appearance"]');
    await page.click('#presets [data-look="original"]');
    const panel = page.locator("#desktop-appearance");
    const bounds = await panel.boundingBox();
    assert.ok(bounds.x >= 0 && bounds.x + bounds.width <= width);
    assert.ok(bounds.y + bounds.height <= 900);
    const firstShot = await page
      .locator("#line-items .shot")
      .first()
      .boundingBox();
    assert.ok(firstShot.y + firstShot.height < bounds.y);
    if (!(await page.locator("#customize").evaluate((el) => el.open)))
      await page.click("#customize summary");
    await page.locator("#clip").selectOption("binder");
    assert.equal(
      await page.locator("#demo").getAttribute("data-clip"),
      "binder",
    );
    for (const preset of ["minimal", "gallery", "original"]) {
      await page.click('#presets [data-look="' + preset + '"]');
      const fits = await page.locator("#line").evaluate(async (stage) => {
        const cards = [...stage.querySelectorAll(".line-item")];
        await Promise.all(
          cards.map((card) => card.querySelector("img").decode()),
        );
        await new Promise((resolve) => requestAnimationFrame(resolve));
        const bounds = stage.getBoundingClientRect();
        const rope = stage.querySelector(".rope");
        const rail = rope.getBoundingClientRect();
        const list = stage.querySelector("#line-items");
        const overflow = list.scrollWidth > list.clientWidth + 1;
        const first = cards[0].getBoundingClientRect();
        const last = cards.at(-1).getBoundingClientRect();
        const centered =
          Math.abs(first.left - bounds.left - (bounds.right - last.right)) < 3;
        return (
          (overflow || centered) &&
          stage.querySelector("#browse-line").hidden === !overflow &&
          cards.length === 3 &&
          cards.every((card) => {
            const img = card.querySelector("img");
            const print = card.querySelector(".shot").getBoundingClientRect();
            const clip = card.querySelector(".clip").getBoundingClientRect();
            const t = (clip.left + clip.width / 2 - rail.left) / rail.width;
            const wireY =
              rail.top + (rail.height * (14 + 4 * Math.min(30, rail.width * 0.02) * t * (1 - t))) / 80;
            return (
              Math.abs(
                img.clientHeight -
                  (img.clientWidth * img.naturalHeight) / img.naturalWidth,
              ) <= 2 &&
              (overflow ||
                (print.left >= bounds.left - 1 &&
                  print.right <= bounds.right + 1)) &&
              print.bottom <= bounds.bottom + 1 &&
              (stage.closest("#demo").dataset.rail === "none"
                ? !clip.height && getComputedStyle(rope).visibility === "hidden"
                : t < 0 || t > 1 || (clip.top <= wireY && clip.bottom >= wireY))
            );
          })
        );
      });
      assert.ok(fits, width + "px " + preset);
    }
    const jump = page.locator("#browse-line");
    if (await jump.isVisible()) {
      await jump.selectOption({ index: 3 });
      const visible = await page.locator("#line-items").evaluate((list) => {
        const box = list.lastElementChild.getBoundingClientRect();
        return (
          list.scrollLeft > 0 && box.right <= list.clientWidth && box.left >= 0
        );
      });
      assert.ok(visible, "last shot is reachable at " + width);
    }
    await page.click("#close-appearance");
  }
});
