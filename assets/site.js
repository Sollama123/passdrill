(() => {
  "use strict";

  // Small site-only enhancements: copy buttons and nav highlighting.
  // No storage, network requests, analytics or demo state belong here.
  async function copyText(text) {
    if (navigator.clipboard?.writeText) {
      await navigator.clipboard.writeText(text);
      return;
    }
    const area = document.createElement("textarea");
    area.value = text;
    area.setAttribute("readonly", "");
    area.style.position = "fixed";
    area.style.opacity = "0";
    document.body.append(area);
    area.select();
    const ok = document.execCommand("copy");
    area.remove();
    if (!ok) throw new Error("copy failed");
  }

  const timers = new WeakMap();
  function flash(button, message, revertAfter = 1600) {
    if (!button.dataset.label) button.dataset.label = button.textContent;
    clearTimeout(timers.get(button));
    button.textContent = message;
    button.classList.add("copied");
    timers.set(button, setTimeout(() => {
      button.textContent = button.dataset.label;
      button.classList.remove("copied");
    }, revertAfter));
  }

  for (const button of document.querySelectorAll("[data-copy]")) {
    button.addEventListener("click", async () => {
      const target = document.querySelector(button.dataset.copy);
      if (!target) return;
      try {
        await copyText(target.textContent);
        flash(button, "Copied ✓");
      } catch {
        const range = document.createRange();
        range.selectNodeContents(target);
        const selection = getSelection();
        selection.removeAllRanges();
        selection.addRange(range);
        flash(button, "Press ⌘C", 2400);
      }
    });
  }

  for (const button of document.querySelectorAll("[data-copy-value]")) {
    button.addEventListener("click", async () => {
      try {
        await copyText(button.dataset.copyValue || "");
        flash(button, "Copied ✓");
      } catch {
        flash(button, "Copy failed");
      }
    });
  }

  const links = [...document.querySelectorAll(".nav-links a[href^='#']")];
  const sections = links
    .map(link => document.querySelector(link.getAttribute("href")))
    .filter(Boolean);
  if (links.length && sections.length && "IntersectionObserver" in window) {
    const visibility = new Map();
    const updateCurrent = () => {
      let current = null;
      let best = 0;
      for (const section of sections) {
        const score = visibility.get(section.id) || 0;
        if (score > best) { best = score; current = section.id; }
      }
      for (const link of links) {
        if (current && link.getAttribute("href") === `#${current}`) {
          link.setAttribute("aria-current", "true");
        } else {
          link.removeAttribute("aria-current");
        }
      }
    };
    const observer = new IntersectionObserver(entries => {
      for (const entry of entries) {
        visibility.set(entry.target.id, entry.isIntersecting ? 1 : 0);
      }
      updateCurrent();
    }, { rootMargin: "-18% 0px -65% 0px", threshold: 0 });
    for (const section of sections) observer.observe(section);
  }
})();
