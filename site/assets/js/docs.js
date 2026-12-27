/* Atrium OS Docs — theme sync, live search, scroll-spy, copy buttons */
(() => {
  "use strict";
  const root = document.documentElement;
  const $ = (s, r = document) => r.querySelector(s);
  const $$ = (s, r = document) => [...r.querySelectorAll(s)];

  // Theme sync with main site
  const themeBtn = $("#docsThemeBtn");
  const syncThemeLabel = () => {
    if (!themeBtn) return;
    const light = root.dataset.theme === "light";
    themeBtn.textContent = light ? "Dark" : "Light";
    themeBtn.setAttribute("aria-label", light ? "Switch to dark mode" : "Switch to light mode");
  };
  syncThemeLabel();
  themeBtn?.addEventListener("click", () => {
    const next = root.dataset.theme === "light" ? "dark" : "light";
    root.dataset.theme = next;
    root.style.colorScheme = next;
    const meta = $('meta[name="theme-color"]');
    if (meta) meta.content = next === "light" ? "#f3f5f9" : "#07090d";
    try { localStorage.setItem("atrium-theme", next); } catch {}
    syncThemeLabel();
  });

  // Mobile sidebar toggle
  const menuBtn = $("#docsMenuBtn");
  const side = $("#docsSide");
  menuBtn?.addEventListener("click", () => side?.classList.toggle("is-open"));
  $$("a", side || document).forEach(a => a.addEventListener("click", () => side?.classList.remove("is-open")));

  // Copy buttons
  $$(".codeblock__copy").forEach(btn => {
    btn.addEventListener("click", async () => {
      const code = btn.closest(".codeblock")?.querySelector("code")?.textContent || "";
      try {
        await navigator.clipboard.writeText(code);
        btn.textContent = "Copied";
        setTimeout(() => { btn.textContent = "Copy"; }, 1600);
      } catch {
        btn.textContent = "Select text";
      }
    });
  });

  // Live section search
  const search = $("#docsSearch");
  const secs = $$(".docs-sec");
  const empty = $("#docsEmpty");
  const sideLinks = $$(".docs-side a[href^='#']");
  const filterDocs = () => {
    const q = (search?.value || "").trim().toLowerCase();
    let shown = 0;
    secs.forEach(sec => {
      const hay = (sec.textContent + " " + (sec.dataset.keywords || "")).toLowerCase();
      const match = !q || hay.includes(q);
      sec.classList.toggle("is-hidden", !match);
      if (match) shown++;
      const link = sideLinks.find(a => a.getAttribute("href") === "#" + sec.id);
      if (link) link.style.display = match ? "" : "none";
    });
    empty?.classList.toggle("is-shown", shown === 0);
  };
  search?.addEventListener("input", filterDocs);
  addEventListener("keydown", e => {
    const typing = /^(INPUT|TEXTAREA)$/.test(document.activeElement?.tagName);
    if ((e.key.toLowerCase() === "k" && (e.ctrlKey || e.metaKey)) || (e.key === "/" && !typing)) {
      e.preventDefault();
      search?.focus();
    } else if (e.key === "Escape" && document.activeElement === search) {
      search.value = "";
      filterDocs();
      search.blur();
    }
  });

  // Scroll-spy for sidebar
  const setActive = id => {
    sideLinks.forEach(a => a.classList.toggle("is-active", a.getAttribute("href") === "#" + id));
  };
  if (secs.length) {
    setActive(secs[0].id);
    const io = new IntersectionObserver(entries => {
      const hit = entries.find(e => e.isIntersecting);
      if (hit) setActive(hit.target.id);
    }, { rootMargin: "-18% 0px -70% 0px" });
    secs.forEach(s => io.observe(s));
  }
})();
