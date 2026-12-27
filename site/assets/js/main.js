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
    idle:    () => ({ w: Math.min(360, vw() - 24), h: 44,  r: 22 }),
    summary: () => ({ w: Math.min(496, vw() - 24), h: 174, r: 28 }),
    toast:   () => ({ w: Math.min(410, vw() - 24), h: 60,  r: 30 }),
    open:    () => ({ w: Math.min(580, vw() - 24), h: 442, r: 30 })
  };
  let mode = "idle", active = 0, toastTimer = 0, lastToast = 0, hoverOpenTimer = 0, hoverCloseTimer = 0;
  const visited = new Set([0]);

  function applySize() {
    const s = SIZES[mode]();
    island.style.width = s.w + "px";
    island.style.height = s.h + "px";
    island.style.borderRadius = s.r + "px";
    island.style.setProperty("--iw", s.w + "px");
    if (mode === "summary") { island.style.setProperty("--sw", s.w + "px"); island.style.setProperty("--sh", s.h + "px"); }
    else { const sm = SIZES.summary(); island.style.setProperty("--sw", sm.w + "px"); island.style.setProperty("--sh", sm.h + "px"); }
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

  // clock (resting pill + hover summary overview)
  const sumTime = $("#sumTime"), sumDate = $("#sumDate");
  const tick = () => {
    const now = new Date();
    const hm = now.toLocaleTimeString([], { hour: "numeric", minute: "2-digit" });
    timeEl.textContent = hm;
    if (sumTime) sumTime.textContent = hm;
    if (sumDate) sumDate.textContent = now.toLocaleDateString([], { weekday: "short", day: "numeric", month: "short" });
  };
  tick(); setInterval(tick, 15000);

  // open / close / hover overview (mirrors real Atrium IslandSummary.qml)
  const openPanel = (tab) => { clearTimeout(toastTimer); clearTimeout(hoverOpenTimer); clearTimeout(hoverCloseTimer); setMode("open"); if (tab) selectTab(tab); setTimeout(() => { if (tab === "launcher") $("#islSearch")?.focus({ preventScroll: true }); }, 380); };
  const closePanel = () => setMode("idle");
  timeEl.addEventListener("click", () => mode === "open" ? closePanel() : openPanel("launcher"));
  $("#sumLaunch")?.addEventListener("click", () => openPanel("launcher"));
  $("#sumClock")?.addEventListener("click", () => openPanel("controls"));
  $$("[data-open-tab]").forEach(btn => btn.addEventListener("click", () => openPanel(btn.dataset.openTab)));
  $$("#sumDock a").forEach(a => a.addEventListener("click", () => setMode("idle")));
  $("#islClose").addEventListener("click", closePanel);
  scrim.addEventListener("click", closePanel);

  island.addEventListener("pointerenter", () => {
    clearTimeout(hoverCloseTimer);
    if (mode === "idle" || mode === "toast") {
      clearTimeout(hoverOpenTimer);
      hoverOpenTimer = setTimeout(() => {
        if (mode === "idle" || mode === "toast") setMode("summary");
      }, 110);
    }
  });
  island.addEventListener("pointerleave", () => {
    clearTimeout(hoverOpenTimer);
    if (mode === "summary") {
      hoverCloseTimer = setTimeout(() => {
        if (mode === "summary") setMode("idle");
      }, 180);
    }
  });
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
  // music — real Atrium MediaCard + Hover Summary + full-track YouTube (Stones Throw) / Audiomack fallback, MUTED BY DEFAULT
  const YT_ID = "gSJeHDlhYls"; // Official Stones Throw Records: Madvillain - All Caps
  const TRACK_ART = "https://image-cdn-ak.spotifycdn.com/image/ab67616d00001e023e3bb917af94bd82074c5d47";
  const TRACK_DUR = 131; // 2:11
  let isPlaying = true, isMuted = true, secPos = 42, activeSrc = "yt";
  let ytPlayer = null, ytReady = false, ytPlaying = false;

  const playBtn = $("#npPlay"), sumPlay = $("#sumPlay");
  const muteBtn = $("#npMute"), sumMute = $("#sumMute");
  const fill = $("#npFill"), sumFill = $("#sumFill");
  const islNp = $("#islNp"), npCur = $("#npCur"), npDur = $("#npDur"), npStatus = $("#npStatus");
  const fmtTime = s => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, "0")}`;

  function syncMusicUi() {
    const pct = ((secPos / TRACK_DUR) * 100).toFixed(2) + "%";
    islNp?.classList.toggle("paused", !isPlaying);
    [playBtn, sumPlay].forEach(b => { if (b) $("use", b).setAttribute("href", isPlaying ? "#i-pause" : "#i-play"); });
    [muteBtn, sumMute].forEach(b => {
      if (!b) return;
      b.classList.toggle("is-muted", isMuted);
      b.title = isMuted ? "Muted — click to unmute" : "Sound on — click to mute";
      $("use", b).setAttribute("href", isMuted ? "#i-mute" : "#i-vol");
    });
    if (npStatus) {
      npStatus.classList.toggle("paused", !isPlaying);
      npStatus.textContent = isPlaying ? (isMuted ? "Playing · Muted" : "Playing") : "Paused";
    }
    if (fill) fill.style.setProperty("--p", pct);
    if (sumFill) sumFill.style.setProperty("--p", pct);
    if (npCur) npCur.textContent = fmtTime(secPos);
  }

  function setMuted(next) {
    isMuted = next;
    if (ytReady && ytPlayer) {
      try { isMuted ? ytPlayer.mute() : ytPlayer.unMute(); } catch {}
    }
    syncMusicUi();
  }

  function togglePlay() {
    isPlaying = !isPlaying;
    if (ytReady && ytPlayer) {
      try {
        if (isMuted) ytPlayer.mute();
        isPlaying ? ytPlayer.playVideo() : ytPlayer.pauseVideo();
      } catch {}
    }
    syncMusicUi();
  }

  // Official YouTube IFrame API (muted by default, full track via Stones Throw)
  window.onYouTubeIframeAPIReady = () => {
    if (!$("#ytPlayer")) return;
    ytPlayer = new YT.Player("ytPlayer", {
      height: "112",
      width: "100%",
      videoId: YT_ID,
      host: "https://www.youtube-nocookie.com",
      playerVars: {
        autoplay: 0,
        mute: 1,
        rel: 0,
        modestbranding: 1,
        playsinline: 1,
        origin: location.origin
      },
      events: {
        onReady: () => {
          ytReady = true;
          try { ytPlayer.mute(); } catch {}
        },
        onStateChange: ev => {
          if (!window.YT) return;
          if (ev.data === YT.PlayerState.PLAYING) {
            ytPlaying = true;
            isPlaying = true;
            if (isMuted) try { ytPlayer.mute(); } catch {}
            const d = ytPlayer.getDuration?.() || 0;
            if (d > 0 && npDur) npDur.textContent = fmtTime(d);
            syncMusicUi();
          } else if (ev.data === YT.PlayerState.PAUSED || ev.data === YT.PlayerState.ENDED) {
            ytPlaying = false;
            isPlaying = false;
            syncMusicUi();
          }
        },
        onError: () => {
          // Automatically fall back to Audiomack if YouTube embed is blocked
          switchSource("am");
        }
      }
    });
  };
  const ytScript = document.createElement("script");
  ytScript.src = "https://www.youtube.com/iframe_api";
  ytScript.async = true;
  document.head.appendChild(ytScript);

  // Source switcher: YouTube (primary) <-> Audiomack (fallback)
  function switchSource(src) {
    activeSrc = src;
    $$(".mc__src").forEach(b => b.classList.toggle("is-active", b.dataset.src === src));
    const ytSlot = $("#ytSlot"), amSlot = $("#amSlot"), amIframe = $("#amIframe");
    if (ytSlot) ytSlot.hidden = (src !== "yt");
    if (amSlot) amSlot.hidden = (src !== "am");
    if (src === "am") {
      if (ytReady && ytPlayer) try { ytPlayer.pauseVideo(); } catch {}
      if (amIframe && !amIframe.getAttribute("src")) amIframe.setAttribute("src", amIframe.dataset.src);
    }
  }
  $$(".mc__src").forEach(b => b.addEventListener("click", () => switchSource(b.dataset.src)));

  [playBtn, sumPlay].forEach(b => b?.addEventListener("click", togglePlay));
  [muteBtn, sumMute].forEach(b => b?.addEventListener("click", () => setMuted(!isMuted)));
  $("#npRestart")?.addEventListener("click", () => {
    secPos = 0;
    if (ytReady && ytPlayer) try { ytPlayer.seekTo(0, true); ytPlayer.playVideo(); } catch {}
    isPlaying = true;
    syncMusicUi();
  });
  $("#npNext")?.addEventListener("click", () => {
    window.open(activeSrc === "am" ? "https://audiomack.com/madvillain/song/all-caps" : `https://www.youtube.com/watch?v=${YT_ID}`, "_blank", "noopener");
  });

  setInterval(() => {
    if (ytReady && ytPlaying && activeSrc === "yt") {
      try {
        const cur = ytPlayer.getCurrentTime?.() || 0;
        const dur = ytPlayer.getDuration?.() || TRACK_DUR;
        secPos = cur;
        const pct = ((cur / Math.max(1, dur)) * 100).toFixed(2) + "%";
        if (fill) fill.style.setProperty("--p", pct);
        if (sumFill) sumFill.style.setProperty("--p", pct);
        if (npCur) npCur.textContent = fmtTime(cur);
        if (npDur && dur > 0) npDur.textContent = fmtTime(dur);
        return;
      } catch {}
    }
    if (!isPlaying) return;
    secPos = (secPos + 0.4) % TRACK_DUR;
    const pct = ((secPos / TRACK_DUR) * 100).toFixed(2) + "%";
    if (fill) fill.style.setProperty("--p", pct);
    if (sumFill) sumFill.style.setProperty("--p", pct);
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
    music: { w: 410, h: 124, r: 28, html: () => `<div class="di di--music"><img src="${TRACK_ART}" alt="" style="width:58px;height:58px;border-radius:14px;object-fit:cover;flex:none"><div class="grow"><div class="t">All Caps</div><div class="s">Madvillain, Madlib, MF DOOM</div><div class="bar" style="height:3px;margin:10px 0 6px"><i style="background:#0a84ff"></i></div><div style="display:flex;justify-content:space-between;font:500 10.5px var(--mono);color:#9aa3b2"><span>0:42</span><span>2:11</span></div></div><span class="eq" style="height:26px;align-self:center"><i></i><i></i><i></i><i></i></span></div>` },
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
