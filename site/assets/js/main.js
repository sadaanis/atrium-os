/* Atrium OS website — Dynamic Island navigation, live desktop preview, demos. No dependencies. */
(() => {
  "use strict";
  const $  = (s, r = document) => r.querySelector(s);
  const $$ = (s, r = document) => [...r.querySelectorAll(s)];
  const reduceMotion = matchMedia("(prefers-reduced-motion: reduce)").matches;
  const root = document.documentElement;
  const wait = ms => new Promise(r => setTimeout(r, ms));

  /* ───────────── Theme (dark/light) ───────────── */
  const ICON_BASE = "assets/img/icons/";
  const iconSrc = (name, theme = root.dataset.theme) => `${ICON_BASE}${theme}/atrium-${name}.svg`;
  const mock = $("#mock");

  function setTheme(t, persist = true) {
    root.dataset.theme = t;
    root.style.colorScheme = t;
    $('meta[name="theme-color"]').content = t === "light" ? "#f3f5f9" : "#07090d";
    $$("img[data-icon]").forEach(img => { img.src = iconSrc(img.dataset.icon); });
    if (mock) mock.dataset.mode = t;
    $$('.seg[data-group="mode"] button').forEach(b => {
      const on = b.dataset.val === t;
      b.classList.toggle("is-active", on); b.setAttribute("aria-checked", on);
    });
    const label = $("#themeLabel"); if (label) label.textContent = t === "light" ? "Light" : "Dark";
    const tile = $("#themeTile use"); if (tile) tile.setAttribute("href", t === "light" ? "#i-sun" : "#i-moon");
    $("#themeTile")?.classList.toggle("is-on", t === "light");
    if (persist) try { localStorage.setItem("atrium-theme", t); } catch {}
  }
  (() => {
    let saved = null; try { saved = localStorage.getItem("atrium-theme"); } catch {}
    const pref = saved || (matchMedia("(prefers-color-scheme: light)").matches ? "light" : "dark");
    // set early flag only; images are created below then synced
    root.dataset.theme = pref; root.style.colorScheme = pref;
  })();

  /* ───────────── Sections + Island ───────────── */
  const sections = $$("[data-section]").map((el, i) => ({
    el, i, id: el.id || "top", name: el.dataset.section, icon: el.dataset.icon, blurb: el.dataset.blurb || ""
  }));
  const island = $("#island");
  const bar = $("#islBar"), panel = $("#islPanel"), toast = $("#islToast"), scrim = $("#islScrim");
  const dotsEl = $("#islDots"), gridEl = $("#islGrid"), timeEl = $("#islTime");
  const vw = () => Math.min(window.innerWidth, document.documentElement.clientWidth || window.innerWidth);
  const SIZES = {
    idle:  () => ({ w: Math.min(360, vw() - 24), h: 44,  r: 22 }),
    toast: () => ({ w: Math.min(410, vw() - 24), h: 60,  r: 30 }),
    open:  () => ({ w: Math.min(580, vw() - 24), h: 372, r: 30 })
  };
  let mode = "idle", active = 0, toastTimer = 0, lastToast = 0;
  const visited = new Set([0]);

  function applySize() {
    const s = SIZES[mode]();
    island.style.width = s.w + "px";
    island.style.height = s.h + "px";
    island.style.borderRadius = s.r + "px";
    island.style.setProperty("--iw", s.w + "px");
    if (mode === "open") { island.style.setProperty("--pw", s.w + "px"); island.style.setProperty("--ph", s.h + "px"); }
    else { const o = SIZES.open(); island.style.setProperty("--pw", o.w + "px"); island.style.setProperty("--ph", o.h + "px"); }
  }
  function setMode(m) {
    mode = m; island.dataset.mode = m; applySize();
    scrim.classList.toggle("on", m === "open");
    document.body.style.overflow = m === "open" ? "hidden" : "";
  }

  // dots
  sections.forEach(s => {
    const b = document.createElement("button");
    b.type = "button"; b.setAttribute("aria-label", s.name); b.title = s.name;
    b.addEventListener("click", () => s.el.scrollIntoView({ behavior: reduceMotion ? "auto" : "smooth", block: "start" }));
    dotsEl.appendChild(b);
  });
  // launcher grid
  function buildGrid(filter = "") {
    const q = filter.trim().toLowerCase();
    gridEl.innerHTML = "";
    const list = sections.filter(s => !q || (s.name + " " + s.blurb).toLowerCase().includes(q));
    list.forEach(s => {
      const a = document.createElement("a");
      a.href = "#" + (s.id === "top" ? "top" : s.id);
      a.innerHTML = `<img data-icon="${s.icon}" src="${iconSrc(s.icon)}" alt="" width="38" height="38"><span>${s.name}</span>`;
      a.addEventListener("click", () => setMode("idle"));
      gridEl.appendChild(a);
    });
    if (!list.length) gridEl.innerHTML = `<div class="isl-empty">Nothing matches “${filter.replace(/[<>&]/g, "")}”</div>`;
  }
  buildGrid();

  function setActive(i) {
    if (i === active) return;
    active = i;
    $$("button", dotsEl).forEach((b, k) => b.classList.toggle("on", k === i));
    const s = sections[i];
    if (!visited.has(i) && mode === "idle" && s.blurb && performance.now() - lastToast > 1800) {
      visited.add(i); showToast(s);
    } else visited.add(i);
  }
  $$("button", dotsEl)[0]?.classList.add("on");

  function showToast(s) {
    lastToast = performance.now();
    $("#toastIco").src = iconSrc(s.icon);
    $("#toastIco").dataset.icon = s.icon;
    $("#toastTitle").textContent = s.name;
    $("#toastBody").textContent = s.blurb;
    setMode("toast");
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => { if (mode === "toast") setMode("idle"); }, 2600);
  }

  const io = new IntersectionObserver(es => {
    es.forEach(e => { if (e.isIntersecting) setActive(sections.findIndex(s => s.el === e.target)); });
  }, { rootMargin: "-45% 0px -50% 0px" });
  sections.forEach(s => io.observe(s.el));

  // scroll ring
  const ring = $("#islRing"); let ticking = false;
  const onScroll = () => {
    if (ticking) return; ticking = true;
    requestAnimationFrame(() => {
      const max = document.documentElement.scrollHeight - innerHeight;
      const p = max > 0 ? Math.min(1, Math.max(0, scrollY / max)) : 0;
      ring.style.strokeDashoffset = (69.1 * (1 - p)).toFixed(2);
      ticking = false;
    });
  };
  addEventListener("scroll", onScroll, { passive: true }); onScroll();

  // clock
  const tick = () => { timeEl.textContent = new Date().toLocaleTimeString([], { hour: "numeric", minute: "2-digit" }); };
  tick(); setInterval(tick, 15000);

  // open / close
  const openPanel = (tab) => { clearTimeout(toastTimer); setMode("open"); if (tab) selectTab(tab); setTimeout(() => $("#islSearch")?.focus({ preventScroll: true }), 420); };
  const closePanel = () => setMode("idle");
  timeEl.addEventListener("click", () => mode === "open" ? closePanel() : openPanel("launcher"));
  $("#islClose").addEventListener("click", closePanel);
  scrim.addEventListener("click", closePanel);
  addEventListener("keydown", e => {
    const typing = /^(INPUT|TEXTAREA)$/.test(document.activeElement?.tagName);
    if ((e.key.toLowerCase() === "k" && (e.ctrlKey || e.metaKey)) || (e.key === "/" && !typing)) { e.preventDefault(); mode === "open" ? closePanel() : openPanel("launcher"); }
    else if (e.key === "Escape" && mode === "open") closePanel();
  });
  addEventListener("resize", applySize);
  island.addEventListener("click", e => { if (mode === "toast") { clearTimeout(toastTimer); setMode("idle"); } });

  // tabs
  function selectTab(name) {
    $$(".ptab").forEach(t => { const on = t.dataset.tab === name; t.classList.toggle("is-active", on); t.setAttribute("aria-selected", on); });
    $$(".pane").forEach(p => p.classList.toggle("is-active", p.dataset.pane === name));
  }
  $$(".ptab").forEach(t => t.addEventListener("click", () => selectTab(t.dataset.tab)));
  // search
  const search = $("#islSearch");
  search.addEventListener("input", () => buildGrid(search.value));
  search.addEventListener("keydown", e => { if (e.key === "Enter") { const a = $("a", gridEl); if (a) { a.click(); } } });
  // controls
  $$("[data-toggle]").forEach(b => b.addEventListener("click", () => b.classList.toggle("is-on")));
  $("#themeTile").addEventListener("click", () => setTheme(root.dataset.theme === "light" ? "dark" : "light"));
  $$(".ctl-slider input").forEach(r => { const f = () => r.style.setProperty("--v", r.value + "%"); r.addEventListener("input", f); f(); });
  // music — ALL CAPS (MF DOOM · Madvillain) visualizer + hover Island to pause + optional original lo-fi synth beat
  const TRACK_DUR = 131; // 2:11
  let userPaused = false, hoverPaused = false, secPos = 42;
  let audioCtx = null, beatTimer = 0, synthOn = false, stepIdx = 0;
  const playBtn = $("#npPlay"), eq = $("#npEq"), fill = $("#npFill");
  const islNp = $("#islNp"), npCur = $("#npCur"), npStatus = $("#npStatus"), npSynth = $("#npSynth");
  const isPlaying = () => !userPaused && !hoverPaused;
  const fmtTime = s => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, "0")}`;

  function syncMusicUi() {
    const active = isPlaying();
    eq.classList.toggle("paused", !active);
    islNp?.classList.toggle("paused", !active);
    $("use", playBtn).setAttribute("href", active ? "#i-pause" : "#i-play");
    if (npStatus) {
      npStatus.textContent = userPaused ? "Paused" : (hoverPaused ? "Paused · hovering Island" : "Playing · hover Island to pause");
    }
    fill.style.setProperty("--p", ((secPos / TRACK_DUR) * 100).toFixed(2) + "%");
    if (npCur) npCur.textContent = fmtTime(secPos);
    if (synthOn && active) startBeat(); else stopBeat();
  }

  // Optional original Web Audio boom-bap groove (synthesized locally, zero copyrighted audio)
  function startBeat() {
    if (beatTimer) return;
    if (!audioCtx) audioCtx = new (window.AudioContext || window.webkitAudioContext)();
    if (audioCtx.state === "suspended") audioCtx.resume().catch(() => {});
    const bpmMs = 155; // ~96 BPM 16th-note groove
    beatTimer = setInterval(() => {
      if (!audioCtx || !synthOn || !isPlaying()) return;
      const t = audioCtx.currentTime;
      const s = stepIdx % 16;
      // Kick on 0, 7, 10
      if (s === 0 || s === 7 || s === 10) {
        const osc = audioCtx.createOscillator(), g = audioCtx.createGain();
        osc.frequency.setValueAtTime(118, t); osc.frequency.exponentialRampToValueAtTime(42, t + 0.14);
        g.gain.setValueAtTime(0.28, t); g.gain.exponentialRampToValueAtTime(0.001, t + 0.22);
        osc.connect(g).connect(audioCtx.destination); osc.start(t); osc.stop(t + 0.23);
      }
      // Snare on 4, 12
      if (s === 4 || s === 12) {
        const buf = audioCtx.createBuffer(1, audioCtx.sampleRate * 0.09, audioCtx.sampleRate);
        const d = buf.getChannelData(0); for (let i = 0; i < d.length; i++) d[i] = (Math.random() * 2 - 1) * (1 - i / d.length);
        const src = audioCtx.createBufferSource(), f = audioCtx.createBiquadFilter(), g = audioCtx.createGain();
        src.buffer = buf; f.type = "bandpass"; f.frequency.value = 1800; g.gain.value = 0.16;
        src.connect(f).connect(g).connect(audioCtx.destination); src.start(t);
      }
      // Subtle swung hat
      if (s % 2 === 0 || s === 15) {
        const buf = audioCtx.createBuffer(1, audioCtx.sampleRate * 0.03, audioCtx.sampleRate);
        const d = buf.getChannelData(0); for (let i = 0; i < d.length; i++) d[i] = (Math.random() * 2 - 1) * (1 - i / d.length);
        const src = audioCtx.createBufferSource(), f = audioCtx.createBiquadFilter(), g = audioCtx.createGain();
        src.buffer = buf; f.type = "highpass"; f.frequency.value = 7200; g.gain.value = 0.05;
        src.connect(f).connect(g).connect(audioCtx.destination); src.start(t);
      }
      stepIdx++;
    }, bpmMs);
  }
  function stopBeat() { if (beatTimer) { clearInterval(beatTimer); beatTimer = 0; } }

  playBtn.addEventListener("click", () => { userPaused = !userPaused; syncMusicUi(); });
  $("#npRestart")?.addEventListener("click", () => { secPos = 0; stepIdx = 0; syncMusicUi(); });
  npSynth?.addEventListener("click", () => {
    synthOn = !synthOn;
    npSynth.classList.toggle("on", synthOn);
    npSynth.textContent = synthOn ? "Audio: Beat" : "Audio: Off";
    syncMusicUi();
  });

  // Hovering over the Dynamic Island pauses playback cleanly and resumes on leave
  island.addEventListener("pointerenter", () => {
    if (!userPaused) { hoverPaused = true; syncMusicUi(); }
  });
  island.addEventListener("pointerleave", () => {
    if (hoverPaused) { hoverPaused = false; syncMusicUi(); }
  });

  setInterval(() => {
    if (!isPlaying()) return;
    secPos = (secPos + 0.4) % TRACK_DUR;
    fill.style.setProperty("--p", ((secPos / TRACK_DUR) * 100).toFixed(2) + "%");
    if (npCur) npCur.textContent = fmtTime(secPos);
  }, 400);
  syncMusicUi();

  /* ───────────── Live desktop preview ───────────── */
  const APPS = [
    ["assistant", "Atrium AI", "Chat, voice and tool calls — local-first."],
    ["store", "Store", "Pacman, AUR and Flatpak in one place."],
    ["appmanager", "App Manager", "Linux, Windows, Android and macOS apps."],
    ["photos", "Photos", "Photos and video with editing, GIFs and info."],
    ["camera", "Camera", "Fast launch, effects and filters."],
    ["notes", "Notes & Tasks", "Markdown, tasks and timed reminders."],
    ["calendar", "Calendar", "Month view that lives in the Island too."],
    ["clock", "Clock", "Alarms, timers and stopwatch."],
    ["calculator", "Calculator", "Clean, balanced layout."],
    ["weather", "Weather", "Forecast at a glance."],
    ["taskmanager", "Task Manager", "Processes, memory and force-kill."],
    ["settings", "Settings", "Every option, searchable."]
  ];
  const dock = $("#mDock"), task = $("#mTask");
  const mk = (n, cls) => { const i = document.createElement("img"); i.dataset.icon = n; i.src = iconSrc(n); i.alt = ""; i.loading = "lazy"; return i; };
  ["store", "photos", "camera", "notes", "calendar", "assistant", "settings"].forEach(n => dock.appendChild(mk(n)));
  ["store", "photos", "notes", "calendar", "assistant", "settings"].forEach(n => task.appendChild(mk(n)));
  const grid = $("#appGrid");
  APPS.forEach(([n, name, desc]) => {
    const d = document.createElement("div"); d.className = "app";
    d.innerHTML = `<img data-icon="${n}" src="${iconSrc(n)}" alt="" width="64" height="64" loading="lazy"><b>${name}</b><span>${desc}</span>`;
    grid.appendChild(d);
  });

  let autoplay = true, autoTimer = 0;
  const PRESETS = ["signature", "macos", "windows", "hyprland"];
  function setSeg(group, val, fromUser) {
    if (fromUser) { autoplay = false; clearInterval(autoTimer); }
    if (group === "mode") { setTheme(val); return; }
    mock.dataset[group] = val;
    $$(`.seg[data-group="${group}"] button`).forEach(b => {
      const on = b.dataset.val === val; b.classList.toggle("is-active", on); b.setAttribute("aria-checked", on);
    });
  }
  $$(".seg").forEach(seg => seg.addEventListener("click", e => {
    const b = e.target.closest("button"); if (!b) return;
    setSeg(seg.dataset.group, b.dataset.val, true);
  }));
  const stage = $(".stage");
  new IntersectionObserver(([e]) => {
    clearInterval(autoTimer);
    if (e.isIntersecting && autoplay && !reduceMotion) {
      autoTimer = setInterval(() => {
        const i = PRESETS.indexOf(mock.dataset.preset);
        setSeg("preset", PRESETS[(i + 1) % PRESETS.length], false);
      }, 3600);
    }
  }, { threshold: .45 }).observe(stage);

  /* ───────────── Island demo ───────────── */
  const demoIsland = $("#demoIsland"), demoIn = $("#demoIn");
  const STATES = {
    idle: { w: 300, h: 44, r: 22, html: () => `<div class="di di--idle"><span class="eq" style="visibility:hidden"></span><span class="t">${new Date().toLocaleTimeString([], { hour: "numeric", minute: "2-digit" })}</span><span class="s">Atrium</span></div>` },
    music: { w: 430, h: 122, r: 34, html: () => `<div class="di di--music"><div class="big" style="display:grid;place-items:center;background:#16191e;border:1px solid rgba(48,209,88,.35)"><svg viewBox="0 0 64 64" width="44" height="44"><path d="M18 22 L32 16 L46 22 L44 39 L37 46 L35 38 L29 38 L27 46 L20 39 Z" fill="#cfd6e0"/><path d="M22 27 L29 29 L23 32 Z M42 27 L35 29 L41 32 Z" fill="#0d1015"/><circle cx="32" cy="21" r="2.2" fill="#e13c4f"/></svg></div><div class="grow"><div class="t">ALL CAPS</div><div class="s">MF DOOM · Madvillain</div><div class="bar" style="margin:12px 0 4px"><i style="background:#30d158"></i></div></div><span class="eq" style="height:34px;align-self:flex-start;margin-top:6px"><i></i><i></i><i></i><i></i></span></div>` },
    timer: { w: 240, h: 48, r: 24, html: () => `<div class="di"><svg class="ring" viewBox="0 0 30 30"><circle class="bg" cx="15" cy="15" r="13"/><circle class="fg" cx="15" cy="15" r="13"/></svg><span class="grow t" id="tmr">04:12</span><span class="s">Tea</span></div>` },
    ai: { w: 350, h: 62, r: 31, html: () => `<div class="di"><span class="orb"></span><div class="grow"><div class="t">Listening…</div><div class="s">“Open Spotify and play something chill”</div></div><span class="wave"><i></i><i></i><i></i><i></i><i></i></span></div>` },
    charge: { w: 290, h: 48, r: 24, html: () => `<div class="di"><svg width="16" height="16" style="color:#30d158"><use href="#i-bolt"/></svg><span class="grow t">Charging</span><span class="batt"><i></i></span><span class="s">82%</span></div>` },
    notify: { w: 410, h: 72, r: 36, html: () => `<div class="di"><img src="${iconSrc("calendar", "dark")}" alt=""><div class="grow"><div class="t">Design review</div><div class="s">Starts in 15 minutes · Room 4</div></div><span class="s">now</span></div>` }
  };
  let demoState = "idle", demoAuto = true, demoTimer = 0, tmrSec = 252, tmrInt = 0;
  async function setDemo(name, fromUser) {
    if (fromUser) { demoAuto = false; clearInterval(demoTimer); }
    const s = STATES[name]; demoState = name;
    $$(".chip").forEach(c => c.classList.toggle("is-active", c.dataset.state === name));
    demoIn.classList.add("swap");
    await wait(reduceMotion ? 0 : 150);
    demoIn.innerHTML = s.html();
    const maxW = Math.min(s.w, $(".demo__screen").clientWidth - 24);
    demoIsland.style.width = maxW + "px"; demoIsland.style.height = s.h + "px"; demoIsland.style.borderRadius = s.r + "px";
    demoIn.classList.remove("swap");
    clearInterval(tmrInt);
    if (name === "timer") { tmrSec = 252; tmrInt = setInterval(() => { const el = $("#tmr"); if (!el) return; tmrSec = tmrSec > 0 ? tmrSec - 1 : 252; el.textContent = String(Math.floor(tmrSec / 60)).padStart(2, "0") + ":" + String(tmrSec % 60).padStart(2, "0"); }, 1000); }
  }
  $("#demoChips").addEventListener("click", e => { const b = e.target.closest(".chip"); if (b) setDemo(b.dataset.state, true); });
  setDemo("idle");
  const demoOrder = ["idle", "music", "timer", "ai", "charge", "notify"];
  new IntersectionObserver(([e]) => {
    clearInterval(demoTimer);
    if (e.isIntersecting && demoAuto && !reduceMotion)
      demoTimer = setInterval(() => setDemo(demoOrder[(demoOrder.indexOf(demoState) + 1) % demoOrder.length]), 3400);
  }, { threshold: .5 }).observe($(".demo__screen"));

  /* ───────────── Liquid glass highlight ───────────── */
  const liquid = $(".mat--liquid"), mats = $("#mats");
  if (liquid && mats) {
    let raf = 0;
    mats.addEventListener("pointermove", e => {
      cancelAnimationFrame(raf);
      raf = requestAnimationFrame(() => {
        const r = liquid.getBoundingClientRect();
        liquid.style.setProperty("--mx", (e.clientX - r.left) + "px");
        liquid.style.setProperty("--my", (e.clientY - r.top) + "px");
      });
    });
    mats.addEventListener("pointerleave", () => { liquid.style.removeProperty("--mx"); liquid.style.removeProperty("--my"); });
  }

  /* ───────────── AI conversation demo ───────────── */
  const SCEN = [
    [["u", "Open Spotify and play something chill"], ["t", "app.open spotify --minimized"], ["t", "media.play “chill”"], ["a", "Done — Spotify is playing in the background. Enjoy!"]],
    [["u", "Remind me to call mom at 6 pm"], ["t", "notes.reminder 18:00 “Call mom”"], ["a", "Added to Notes & Tasks as a reminder for 6:00 PM ✓"]],
    [["u", "Take a photo with the heart filter"], ["t", "camera.open"], ["t", "camera.effect heart"], ["t", "camera.capture"], ["a", "Saved to Photos — want me to open it?"]]
  ];
  const chat = $("#aiChat"); let aiRun = 0, aiScene = 0;
  async function playScene(i) {
    const my = ++aiRun; aiScene = i;
    $$("#aiTabs button").forEach(b => b.classList.toggle("is-active", +b.dataset.s === i));
    chat.innerHTML = "";
    for (const [kind, text] of SCEN[i]) {
      if (my !== aiRun) return;
      if (kind === "a") {
        const t = document.createElement("div"); t.className = "typing"; t.innerHTML = "<i></i><i></i><i></i>"; chat.appendChild(t);
        await wait(reduceMotion ? 0 : 900); if (my !== aiRun) return; t.remove();
      } else await wait(reduceMotion ? 0 : kind === "u" ? 500 : 650);
      if (my !== aiRun) return;
      const d = document.createElement("div");
      d.className = kind === "t" ? "tool" : "msg " + kind; d.textContent = text; chat.appendChild(d);
    }
    await wait(reduceMotion ? 3000 : 3400);
    if (my === aiRun && aiAuto) playScene((i + 1) % SCEN.length);
  }
  let aiAuto = true;
  $("#aiTabs").addEventListener("click", e => { const b = e.target.closest("button"); if (!b) return; aiAuto = false; playScene(+b.dataset.s); });
  new IntersectionObserver(([e]) => { if (e.isIntersecting) { if (!chat.children.length || !aiAuto) playScene(aiScene); } else aiRun++; }, { threshold: .35 }).observe($(".aiwin"));

  /* ───────────── Reveal ───────────── */
  ["grid3", "grid4", "bento", "appgrid", "mats", "stack"].forEach(c => $$("." + c).forEach(g => [...g.children].forEach((k, i) => k.style.setProperty("--d", (i * 0.06).toFixed(2) + "s"))));
  const rio = new IntersectionObserver(es => es.forEach(e => { if (e.isIntersecting) { e.target.classList.add("in"); rio.unobserve(e.target); } }), { threshold: .12, rootMargin: "0px 0px -6% 0px" });
  $$(".reveal").forEach(el => rio.observe(el));
  // stagger children of revealed grids
  $$(".grid3,.grid4,.bento,.appgrid,.mats,.stack").forEach(g => [...g.children].forEach(k => { k.classList.add("reveal"); rio.observe(k); }));

  /* ───────────── init ───────────── */
  setTheme(root.dataset.theme, false);
  applySize();
  // gentle welcome toast once the page settles
  if (!reduceMotion) setTimeout(() => { if (mode === "idle" && scrollY < 200) showToast({ name: "Welcome to Atrium OS", icon: "assistant", blurb: "Press Ctrl K or tap the time to open the menu." }); }, 1800);
})();
