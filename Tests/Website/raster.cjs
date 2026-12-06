const assert = require("node:assert/strict");
const { test } = require("node:test");
const { chromium } = require("playwright-core");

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

test("appearance samples keep their image proportions and fit on the line", async (t) => {
  const browser = await chromium.launch({
    channel: "chrome",
    executablePath: process.env.CHROME_PATH || undefined,
  });
  t.after(() => browser.close());
  const page = await browser.newPage();
  await page.goto(
    process.env.KODI_PREVIEW_URL || "http://127.0.0.1:8743/#appearance",
  );
  for (const width of [390, 768, 1728]) {
    await page.setViewportSize({ width, height: 900 });
    for (const preset of ["minimal", "gallery", "original"]) {
      await page.click('[data-look="' + preset + '"]');
      const fits = await page.locator("#mini").evaluate(async (stage) => {
        const img = stage.querySelector("img");
        await img.decode();
        const print = img.parentElement.getBoundingClientRect();
        const frame = stage.getBoundingClientRect();
        const peg = stage.querySelector(".clip").getBoundingClientRect();
        const rope = getComputedStyle(stage, "::before");
        const ropeY =
          frame.top + parseFloat(rope.top) + parseFloat(rope.height);
        return {
          proportion:
            Math.abs(
              img.clientHeight -
                (img.clientWidth * img.naturalHeight) / img.naturalWidth,
            ) <= 1,
          inside:
            print.left >= frame.left &&
            print.right <= frame.right &&
            print.top >= frame.top &&
            print.bottom <= frame.bottom,
          attached:
            stage.dataset.preset === "gallery"
              ? !peg.height && rope.visibility === "hidden"
              : peg.top >= frame.top && peg.top <= ropeY && peg.bottom >= ropeY,
        };
      });
      assert.deepEqual(
        fits,
        { proportion: true, inside: true, attached: true },
        width + "px " + preset,
      );
    }
  }
});
