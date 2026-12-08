"use strict";
(() => {
  const $ = (id) => document.getElementById(id);
  const root = document.documentElement;
  const desk = $("demo");
  const reduced =
    window.matchMedia?.("(prefers-reduced-motion: reduce)").matches ?? false;
  const frame = (fn) =>
    window.requestAnimationFrame ? requestAnimationFrame(fn) : fn();
  root.classList.add("js");

  const clock = $("clock");
  function tick() {
    const now = new Date();
    clock.dateTime = now.toISOString();
    clock.textContent = now
      .toLocaleString("en-GB", {
        weekday: "short",
        day: "numeric",
        month: "short",
        hour: "2-digit",
        minute: "2-digit",
      })
      .replace(",", "");
  }
  tick();
  setInterval(tick, 20000);

  const reveals = [...document.querySelectorAll("[data-reveal]")];
  for (const el of reveals) {
    const group = el.closest("section, article") || document.body;
    const index = [...group.querySelectorAll("[data-reveal]")].indexOf(el);
    el.style.setProperty("--d", Math.min(index, 6) * 80 + "ms");
  }
  if (window.IntersectionObserver && !reduced) {
    const seen = new IntersectionObserver(
      (entries) => {
        for (const entry of entries)
          if (entry.isIntersecting) {
            entry.target.classList.add("in");
            seen.unobserve(entry.target);
          }
      },
      { rootMargin: "0px 0px -8% 0px" },
    );
    for (const el of reveals) seen.observe(el);
  } else for (const el of reveals) el.classList.add("in");

  const mark = document.querySelector(".footer-mark");
  if (window.IntersectionObserver && !reduced) {
    const draw = new IntersectionObserver(
      ([entry]) => {
        if (!entry.isIntersecting) return;
        mark.classList.add("drawn");
        draw.disconnect();
      },
      { threshold: 0.35 },
    );
    draw.observe(mark);
  } else mark.classList.add("drawn");

  const notch = $("notch");
  const caption = $("screen-caption");
  const stages = [
    [0.1, "away", "The pointer heads for the top of the screen."],
    [0.28, "rest", "The pointer rests at the notch."],
    [0.48, "drop", "The line drops with the newest shots."],
    [0.74, "use", "Point at a shot to lift it. Click to open it."],
    [Infinity, "hide", "Move away and the line tucks back up."],
  ];
  let pending = false;
  function stage() {
    pending = false;
    const rect = notch.getBoundingClientRect();
    const view = window.innerHeight || 800;
    const travel = rect.height - view;
    const p =
      travel > 80
        ? -rect.top / travel
        : (view * 0.85 - rect.top) / (rect.height + view * 0.2);
    const [, name, text] = stages.find(([end]) => p < end);
    if (notch.dataset.stage === name) return;
    notch.dataset.stage = name;
    caption.textContent = text;
    for (const row of notch.querySelectorAll("[data-step]"))
      row.classList.toggle(
        "on",
        row.dataset.step === name ||
          (row.dataset.step === "rest" && name === "drop"),
      );
  }
  const schedule = () => {
    if (!pending) {
      pending = true;
      frame(stage);
    }
  };
  window.addEventListener("scroll", schedule, { passive: true });
  window.addEventListener("resize", schedule);
  stage();

  const find = $("find");
  const count = $("find-count");
  const shots = [...document.querySelectorAll(".find-shot")];
  const fold = (text) =>
    text
      .toLowerCase()
      .normalize("NFD")
      .replace(/[\u0300-\u036f]/g, "");
  const texts = shots.map((shot) =>
    fold(
      shot.dataset.words +
        " " +
        shot.querySelector("img:not(.peg)").alt +
        " " +
        shot.textContent,
    ),
  );
  function search() {
    const words = fold(find.value).split(/\s+/).filter(Boolean);
    let matches = 0;
    shots.forEach((shot, i) => {
      const hit = words.every((word) => texts[i].includes(word));
      shot.classList.toggle("miss", !hit);
      if (hit) matches++;
    });
    for (const tab of document.querySelectorAll("[data-query]"))
      tab.setAttribute(
        "aria-pressed",
        String(fold(tab.dataset.query) === words.join(" ")),
      );
    count.textContent = !words.length
      ? shots.length + " shots on the line."
      : matches
        ? matches +
          " of " +
          shots.length +
          (matches === 1 ? " shot matches." : " shots match.")
        : "No shot has all of those words.";
  }
  find.addEventListener("input", search);
  find.addEventListener("keydown", (event) => {
    if (event.key === "Escape") {
      find.value = "";
      search();
    }
  });
  for (const tab of document.querySelectorAll("[data-query]"))
    tab.addEventListener("click", () => {
      find.value = tab.dataset.query;
      search();
    });
  $("find-clear").addEventListener("click", () => {
    find.value = "";
    search();
    find.focus();
  });
  search();

  const names = {
    minimal: "Minimal",
    gallery: "Gallery",
    original: "Original",
    custom: "outline and binder clip",
  };
  function set(id, value) {
    const field = $(id);
    field.value = value;
    field.dispatchEvent(new Event("change", { bubbles: true }));
  }
  for (const button of document.querySelectorAll("[data-hang]"))
    button.addEventListener("click", () => {
      const look = button.dataset.hang;
      document
        .querySelector('[data-look="' + (look === "custom" ? "minimal" : look) + '"]')
        .click();
      if (look === "custom") {
        set("frame", "border");
        set("clip", "binder");
        set("rail", "straight");
      }
      $("status").textContent =
        "The " + names[look] + " look is on the line.";
      desk.scrollIntoView?.({ behavior: reduced ? "auto" : "smooth" });
      desk.dispatchEvent(new Event("kodi:reveal"));
    });

  const viewer = $("viewer");
  if (window.MutationObserver)
    new MutationObserver(() => {
      if (viewer.open) $("viewer-size").textContent = $("dimensions").textContent;
    }).observe(viewer, { attributes: true, attributeFilter: ["open"] });

  const tags = [...document.querySelectorAll(".faq-tag")];
  function choose(tag, focus) {
    for (const other of tags) {
      const on = other === tag;
      other.setAttribute("aria-selected", String(on));
      other.tabIndex = on ? 0 : -1;
      $(other.getAttribute("aria-controls")).hidden = !on;
    }
    if (focus) tag.focus();
  }
  tags.forEach((tag, i) => {
    tag.addEventListener("click", () => choose(tag));
    tag.addEventListener("keydown", (event) => {
      const step = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[
        event.key
      ];
      if (!step) return;
      event.preventDefault();
      choose(tags[(i + step + tags.length) % tags.length], true);
    });
  });
})();
