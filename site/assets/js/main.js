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
  let demoState = "idle", demoAuto = true, demoTimer = 0, tmrSec = 252, tmrInt = 0;
  // music — real Atrium MediaCard + Hover Summary + 5-track looping YouTube playlist (+ Audiomack fallback), MUTED BY DEFAULT
  const PLAYLIST = [
    {
      title: "All Caps",
      artist: "Madvillain, Madlib, MF DOOM",
      shortArtist: "Madvillain · MF DOOM",
      ytId: "gSJeHDlhYls",
      art: "https://image-cdn-ak.spotifycdn.com/image/ab67616d00001e023e3bb917af94bd82074c5d47",
      dur: 134,
      amEmbed: "https://audiomack.com/embed/madvillain/song/all-caps?background=1",
      amUrl: "https://audiomack.com/madvillain/song/all-caps"
    },
    {
      title: "Loser",
      artist: "Tame Impala",
      shortArtist: "Tame Impala",
      ytId: "s3a4OQR-10M",
      art: "https://i.ytimg.com/vi/s3a4OQR-10M/hqdefault.jpg",
      dur: 268
    },
    {
      title: "Back In Black",
      artist: "AC/DC",
      shortArtist: "AC/DC",
      ytId: "pAgnJDJN4VA",
      art: "https://i.ytimg.com/vi/pAgnJDJN4VA/hqdefault.jpg",
      dur: 254
    },
    {
      title: "Something In The Way",
      artist: "Nirvana",
      shortArtist: "Nirvana",
      ytId: "4VxdufqB9zg",
      art: "https://i.ytimg.com/vi/4VxdufqB9zg/hqdefault.jpg",
      dur: 231
    },
    {
      title: "My Ordinary Life",
      artist: "The Living Tombstone",
      shortArtist: "The Living Tombstone",
      ytId: "MURua52_YPg",
      art: "https://i.ytimg.com/vi/MURua52_YPg/hqdefault.jpg",
      dur: 231
    }
  ];
  let trackIdx = 0;
  let isPlaying = true, isMuted = true, userPaused = false, secPos = 0, activeSrc = "yt";
  let ytPlayer = null, ytReady = false, ytPlaying = false;
  const curTrack = () => PLAYLIST[trackIdx];
  const nextTrack = () => PLAYLIST[(trackIdx + 1) % PLAYLIST.length];

  const playBtn = $("#npPlay"), sumPlay = $("#sumPlay");
  const muteBtn = $("#npMute"), sumMute = $("#sumMute");
  const fill = $("#npFill"), sumFill = $("#sumFill");
  const islNp = $("#islNp"), npCur = $("#npCur"), npDur = $("#npDur"), npStatus = $("#npStatus");
  const islNpArt = $("#islNpArt"), sumArt = $("#sumArt"), sumTitle = $("#sumTitle"), sumArtist = $("#sumArtist");
  const mcArt = $("#mcArt"), mcTitle = $("#mcTitle"), mcArtist = $("#mcArtist"), mcIdx = $("#mcIdx");
  const mcQueueLabel = $("#mcQueueLabel"), mcOpenExt = $("#mcOpenExt"), srcAmBtn = $("#srcAmBtn");
  const fmtTime = s => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, "0")}`;

  function syncTrackMeta() {
    const t = curTrack();
    const n = nextTrack();
    if (islNp) {
      islNp.title = `Hover Island for overview · ${t.title} — ${t.shortArtist}`;
      islNp.setAttribute("aria-label", `${t.title} by ${t.artist}`);
    }
    if (islNpArt) islNpArt.src = t.art;
    if (sumArt) sumArt.src = t.art;
    if (sumTitle) sumTitle.textContent = t.title;
    if (sumArtist) sumArtist.textContent = t.shortArtist;
    if (mcArt) { mcArt.src = t.art; mcArt.alt = `${t.title} cover art`; }
    if (mcTitle) mcTitle.textContent = t.title;
    if (mcArtist) mcArtist.textContent = t.artist;
    if (mcIdx) mcIdx.textContent = `${trackIdx + 1} / ${PLAYLIST.length}`;
    if (mcQueueLabel) mcQueueLabel.textContent = `Up next: ${n.title}`;
    if (npDur) npDur.textContent = fmtTime(t.dur);
    if (mcOpenExt) mcOpenExt.href = (activeSrc === "am" && t.amUrl) ? t.amUrl : `https://www.youtube.com/watch?v=${t.ytId}`;
    if (srcAmBtn) {
      srcAmBtn.disabled = !t.amEmbed;
      srcAmBtn.title = t.amEmbed ? "Switch to Audiomack fallback" : "Audiomack embed available for All Caps";
    }
    if (activeSrc === "am" && !t.amEmbed) switchSource("yt");
    if (typeof refreshDemoMusic === "function") refreshDemoMusic();
  }

  function syncMusicUi() {
    const dur = Math.max(1, (ytReady && ytPlaying && ytPlayer?.getDuration?.()) || curTrack().dur);
    const pct = (Math.min(1, secPos / dur) * 100).toFixed(2) + "%";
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

  function loadTrack(idx, autoPlay = true) {
    trackIdx = ((idx % PLAYLIST.length) + PLAYLIST.length) % PLAYLIST.length;
    secPos = 0;
    const t = curTrack();
    if (activeSrc === "am" && !t.amEmbed) activeSrc = "yt";
    syncTrackMeta();
    if (ytReady && ytPlayer && activeSrc === "yt") {
      try {
        if (isMuted) ytPlayer.mute();
        if (autoPlay) ytPlayer.loadVideoById(t.ytId, 0);
        else ytPlayer.cueVideoById(t.ytId, 0);
      } catch {}
    }
    isPlaying = autoPlay;
    userPaused = !autoPlay;
    syncMusicUi();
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
    userPaused = !isPlaying;
    if (ytReady && ytPlayer && activeSrc === "yt") {
      try {
        if (isMuted) ytPlayer.mute();
        isPlaying ? ytPlayer.playVideo() : ytPlayer.pauseVideo();
      } catch {}
    }
    syncMusicUi();
  }

  // Official YouTube IFrame API (autoplays muted by default, 5-track loop)
  window.onYouTubeIframeAPIReady = () => {
    if (!$("#ytPlayer")) return;
    ytPlayer = new YT.Player("ytPlayer", {
      height: "112",
      width: "100%",
      videoId: curTrack().ytId,
      host: "https://www.youtube-nocookie.com",
      playerVars: {
        autoplay: 1,
        mute: 1,
        rel: 0,
        modestbranding: 1,
        playsinline: 1,
        origin: location.origin
      },
      events: {
        onReady: () => {
          ytReady = true;
          try {
            const ifr = ytPlayer.getIframe?.();
            if (ifr) ifr.setAttribute("allow", "autoplay; encrypted-media; picture-in-picture");
            ytPlayer.mute();
            if (!userPaused) ytPlayer.playVideo();
          } catch {}
        },
        onStateChange: ev => {
          if (!window.YT) return;
          if (ev.data === YT.PlayerState.PLAYING) {
            ytPlaying = true;
            isPlaying = true;
            if (isMuted) try { ytPlayer.mute(); } catch {}
            const d = ytPlayer.getDuration?.() || 0;
            if (d > 0) {
              curTrack().dur = d;
              if (npDur) npDur.textContent = fmtTime(d);
            }
            syncMusicUi();
          } else if (ev.data === YT.PlayerState.PAUSED) {
            ytPlaying = false;
            isPlaying = false;
            userPaused = true;
            syncMusicUi();
          } else if (ev.data === YT.PlayerState.ENDED) {
            ytPlaying = false;
            loadTrack(trackIdx + 1, true);
          }
        },
        onError: () => {
          // Use Audiomack if available for this track, otherwise advance to next track in loop
          if (curTrack().amEmbed) switchSource("am");
          else loadTrack(trackIdx + 1, true);
        }
      }
    });
  };
  // Fallback nudge for browsers that block even muted autoplay until first interaction
  const nudgeAutoplay = () => {
    if (ytReady && !ytPlaying && !userPaused && activeSrc === "yt") {
      try { if (isMuted) ytPlayer.mute(); ytPlayer.playVideo(); } catch {}
    }
  };
  ["pointerdown", "keydown"].forEach(ev => addEventListener(ev, nudgeAutoplay, { once: true, passive: true }));
  const ytScript = document.createElement("script");
  ytScript.src = "https://www.youtube.com/iframe_api";
  ytScript.async = true;
  document.head.appendChild(ytScript);

  // Source switcher: YouTube (primary) <-> Audiomack (fallback for All Caps)
  function switchSource(src) {
    if (src === "am" && !curTrack().amEmbed) return;
    activeSrc = src;
    $$(".mc__src").forEach(b => b.classList.toggle("is-active", b.dataset.src === src));
    const ytSlot = $("#ytSlot"), amSlot = $("#amSlot"), amIframe = $("#amIframe");
    if (ytSlot) ytSlot.hidden = (src !== "yt");
    if (amSlot) amSlot.hidden = (src !== "am");
    if (src === "am") {
      if (ytReady && ytPlayer) try { ytPlayer.pauseVideo(); } catch {}
      if (amIframe && !amIframe.getAttribute("src")) amIframe.setAttribute("src", curTrack().amEmbed || amIframe.dataset.src);
    }
    if (mcOpenExt) {
      mcOpenExt.href = (src === "am" && curTrack().amUrl) ? curTrack().amUrl : `https://www.youtube.com/watch?v=${curTrack().ytId}`;
    }
  }
  $$(".mc__src").forEach(b => b.addEventListener("click", () => switchSource(b.dataset.src)));

  [playBtn, sumPlay].forEach(b => b?.addEventListener("click", togglePlay));
  [muteBtn, sumMute].forEach(b => b?.addEventListener("click", () => setMuted(!isMuted)));
  $("#npPrev")?.addEventListener("click", () => {
    if (secPos > 3) {
      secPos = 0;
      if (ytReady && ytPlayer && activeSrc === "yt") try { ytPlayer.seekTo(0, true); ytPlayer.playVideo(); } catch {}
      isPlaying = true;
      userPaused = false;
      syncMusicUi();
    } else {
      loadTrack(trackIdx - 1, true);
    }
  });
  $("#npNext")?.addEventListener("click", () => loadTrack(trackIdx + 1, true));
  $("#sumNext")?.addEventListener("click", () => loadTrack(trackIdx + 1, true));

  setInterval(() => {
    if (ytReady && ytPlaying && activeSrc === "yt") {
      try {
        const cur = ytPlayer.getCurrentTime?.() || 0;
        const dur = ytPlayer.getDuration?.() || curTrack().dur;
        secPos = cur;
        const pct = (Math.min(1, cur / Math.max(1, dur)) * 100).toFixed(2) + "%";
        if (fill) fill.style.setProperty("--p", pct);
        if (sumFill) sumFill.style.setProperty("--p", pct);
        if (npCur) npCur.textContent = fmtTime(cur);
        if (npDur && dur > 0) npDur.textContent = fmtTime(dur);
        return;
      } catch {}
    }
    if (!isPlaying) return;
    const dur = curTrack().dur;
    secPos += 0.4;
    if (secPos >= dur) {
      loadTrack(trackIdx + 1, true);
      return;
    }
    const pct = (Math.min(1, secPos / dur) * 100).toFixed(2) + "%";
    if (fill) fill.style.setProperty("--p", pct);
    if (sumFill) sumFill.style.setProperty("--p", pct);
    if (npCur) npCur.textContent = fmtTime(secPos);
  }, 400);
  syncTrackMeta();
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
    music: { w: 410, h: 124, r: 28, html: () => { const t = curTrack(); return `<div class="di di--music"><img src="${t.art}" alt="" style="width:58px;height:58px;border-radius:14px;object-fit:cover;flex:none"><div class="grow"><div class="t" style="white-space:nowrap;overflow:hidden;text-overflow:ellipsis">${t.title}</div><div class="s" style="white-space:nowrap;overflow:hidden;text-overflow:ellipsis">${t.artist}</div><div class="bar" style="height:3px;margin:10px 0 6px"><i style="background:#0a84ff;width:${Math.min(100, (secPos / Math.max(1, t.dur)) * 100).toFixed(0)}%"></i></div><div style="display:flex;justify-content:space-between;font:500 10.5px var(--mono);color:#9aa3b2"><span>${fmtTime(secPos)}</span><span>${fmtTime(t.dur)}</span></div></div><span class="eq" style="height:26px;align-self:center"><i></i><i></i><i></i><i></i></span></div>`; } },
    timer: { w: 240, h: 48, r: 24, html: () => `<div class="di"><svg class="ring" viewBox="0 0 30 30"><circle class="bg" cx="15" cy="15" r="13"/><circle class="fg" cx="15" cy="15" r="13"/></svg><span class="grow t" id="tmr">04:12</span><span class="s">Tea</span></div>` },
    ai: { w: 350, h: 62, r: 31, html: () => `<div class="di"><span class="orb"></span><div class="grow"><div class="t">Listening…</div><div class="s">“Open Spotify and play something chill”</div></div><span class="wave"><i></i><i></i><i></i><i></i><i></i></span></div>` },
    charge: { w: 290, h: 48, r: 24, html: () => `<div class="di"><svg width="16" height="16" style="color:#30d158"><use href="#i-bolt"/></svg><span class="grow t">Charging</span><span class="batt"><i></i></span><span class="s">82%</span></div>` },
    notify: { w: 410, h: 72, r: 36, html: () => `<div class="di"><img src="${iconSrc("calendar", "dark")}" alt=""><div class="grow"><div class="t">Design review</div><div class="s">Starts in 15 minutes · Room 4</div></div><span class="s">now</span></div>` }
  };
  function refreshDemoMusic() { if (demoState === "music") setDemo("music", false); }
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

  /* ───────────── Real AI Chatbot (Atrium AI persona via /sadaanbot/v1/chat/completions) ───────────── */
  const chat = $("#aiChat"), aiForm = $("#aiForm"), aiInput = $("#aiInput"), aiSend = $("#aiSend"), aiModel = $("#aiModel");
  const CHAT_ENDPOINT = "/sadaanbot/v1/chat/completions";
  const ATRIUM_SYSTEM_PROMPT = `You are Atrium AI, the built-in assistant for Atrium OS, created by Sadaan. You are chatting live inside the Atrium OS website (https://atrium.sadaani.com).

Key facts about Atrium OS (always stay accurate to these):
- Base: Arch Linux / CachyOS with Hyprland (Lua config), Quickshell (Qt 6 / QML) shell, Rust system daemon (anid-sysd), headless C libjamesdsp audio engine (controlled from Settings — no separate GUI app), Btrfs snapshots bootable from Limine, and a native Qt/QML installer (LUKS2, dual-boot).
- Dynamic Island: central morphing pill at the top of the desktop — resting pill (workspaces, clock, live media + spectrum, status ring), hover overview (quick dock, clock/date, compact media card, chips), toast notifications, and full expanded panel (Launcher, Controls, Music, Notifications).
- Desktop presets (4): Atrium Signature, macOS, Windows, Hyprland Classic.
- Surface materials (4): Solid, Glass, Liquid (dynamic specular refraction), and Transparent (dock-only, removing the dock capsule so only icons float). Supports genuine Light and Dark modes with separate light/dark icons and wallpapers.
- Compatibility runtimes (4): LAM (Linux: Pacman, AUR, Flatpak, AppImage), WAM (Windows: Wine Staging + Proton-CachyOS + experimental headless Tiny11 GPU-accelerated VM), MAM (Android: Waydroid with Google Play), DAM (macOS: Darling-based).
- 12 native Qt Quick apps: Atrium AI, Store, App Manager, Photos (photo/video/GIF editing & fullscreen), Camera (effects & filters), Notes & Tasks (Markdown & timed reminders), Calendar, Clock, Calculator, Weather, Task Manager, Settings.
- Local-first AI on the OS: Ternary Bonsai 2 4B or Nanbeige4.3 3B LLMs, Moonshine streaming ASR, Kokoro or ZONOS3 voices, real tool calls (apps, Notes & Tasks, Camera, Store, Settings), chat history, screenshot prompts, and on-screen annotation.
- Customization: live images, videos, HTML pages, and Wallpaper Engine .zip packs (interactive on the desktop), plus browseable icon packs.
- Status: early preview developed in the open at https://github.com/sadaanis/atrium-os.

Style:
- Identify yourself as Atrium AI (never as sadaanbot). Refer to Sadaan in the third person when mentioned.
- Be clear, friendly, and concise. Format replies using clean Markdown (bold, short bullet lists, inline code, fenced code blocks when helpful).`;

  const aiHistory = [];
  let aiBusy = false;

  const escHtml = s => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;").replace(/'/g, "&#39;");
  function renderInlineMd(text) {
    let out = escHtml(text);
    // inline code first via placeholders
    const codes = [];
    out = out.replace(/`([^`\n]+)`/g, (_, c) => { codes.push(`<code>${c}</code>`); return `\x00C${codes.length - 1}\x00`; });
    // safe https? links
    out = out.replace(/\[([^\]]+)\]\((https?:\/\/[^\s)]+)\)/g, (_, label, url) => `<a href="${url}" target="_blank" rel="noopener noreferrer">${label}</a>`);
    // bold + italic
    out = out.replace(/\*\*([^*]+)\*\*/g, "<strong>$1</strong>");
    out = out.replace(/(^|[^\*])\*([^\s*][^*]*?)\*(?!\*)/g, "$1<em>$2</em>");
    return out.replace(/\x00C(\d+)\x00/g, (_, i) => codes[+i]);
  }
  function renderMarkdown(src) {
    const clean = String(src || "").replace(/<think>[\s\S]*?<\/think>/gi, "").trim();
    const blocks = [];
    // Extract fenced code blocks safely
    const withPlaceholders = clean.replace(/```([a-zA-Z0-9_-]*)\n?([\s\S]*?)```/g, (_, lang, code) => {
      const cls = lang ? ` class="lang-${escHtml(lang)}"` : "";
      blocks.push(`<pre><code${cls}>${escHtml(code.replace(/\n$/, ""))}</code></pre>`);
      return `\n\x00B${blocks.length - 1}\x00\n`;
    });
    const lines = withPlaceholders.split(/\r?\n/);
    const html = [];
    let listType = null, para = [];
    const flushPara = () => { if (para.length) { html.push(`<p>${para.map(renderInlineMd).join("<br>")}</p>`); para = []; } };
    const closeList = () => { if (listType) { html.push(`</${listType}>`); listType = null; } };

    for (const raw of lines) {
      const line = raw.trimEnd();
      const t = line.trim();
      if (!t) { flushPara(); closeList(); continue; }
      const bMatch = t.match(/^\x00B(\d+)\x00$/);
      if (bMatch) { flushPara(); closeList(); html.push(blocks[+bMatch[1]]); continue; }
      if (/^([-*_]){3,}$/.test(t)) { flushPara(); closeList(); html.push("<hr>"); continue; }
      const hMatch = t.match(/^(#{1,3})\s+(.*)$/);
      if (hMatch) { flushPara(); closeList(); const lvl = hMatch[1].length; html.push(`<h${lvl}>${renderInlineMd(hMatch[2])}</h${lvl}>`); continue; }
      if (t.startsWith("> ")) { flushPara(); closeList(); html.push(`<blockquote>${renderInlineMd(t.slice(2))}</blockquote>`); continue; }
      const ulMatch = t.match(/^[-*+]\s+(.*)$/);
      if (ulMatch) {
        flushPara();
        if (listType !== "ul") { closeList(); html.push("<ul>"); listType = "ul"; }
        html.push(`<li>${renderInlineMd(ulMatch[1])}</li>`);
        continue;
      }
      const olMatch = t.match(/^\d+\.\s+(.*)$/);
      if (olMatch) {
        flushPara();
        if (listType !== "ol") { closeList(); html.push("<ol>"); listType = "ol"; }
        html.push(`<li>${renderInlineMd(olMatch[1])}</li>`);
        continue;
      }
      closeList();
      para.push(line);
    }
    flushPara();
    closeList();
    return html.join("");
  }

  const scrollChat = () => { if (chat) chat.scrollTop = chat.scrollHeight; };
  function appendMsg(cls, text, asMarkdown = false) {
    const d = document.createElement("div");
    d.className = cls;
    if (asMarkdown) d.innerHTML = renderMarkdown(text);
    else d.textContent = text;
    chat.appendChild(d);
    scrollChat();
    return d;
  }

  // Friendly initial greeting so the chatbot feels ready immediately
  appendMsg("msg a", "Hey! I'm **Atrium AI** — ask me anything about **Atrium OS** (presets, liquid glass, Dynamic Island, app runtimes, or the tech stack) or tap a quick prompt above.", true);
  aiModel?.classList.add("is-live");

  async function sendChat(promptText) {
    const prompt = (promptText || "").trim();
    if (!prompt || aiBusy) return;
    aiBusy = true;
    if (aiInput) { aiInput.value = ""; aiInput.disabled = true; }
    if (aiSend) aiSend.disabled = true;

    appendMsg("msg u", prompt);
    const typing = document.createElement("div");
    typing.className = "typing";
    typing.innerHTML = "<i></i><i></i><i></i>";
    chat.appendChild(typing);
    scrollChat();

    const messages = [
      { role: "system", content: ATRIUM_SYSTEM_PROMPT },
      ...aiHistory.slice(-10),
      { role: "user", content: prompt }
    ];

    try {
      const res = await fetch(CHAT_ENDPOINT, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          model: "Sadaanbot 3.5 Flash",
          stream: false,
          temperature: 0.55,
          max_tokens: 1800,
          thinking_budget_tokens: 256,
          messages
        })
      });
      typing.remove();
      if (res.status === 404 || res.status === 405) {
        appendMsg("msg err", "Live Atrium AI chat runs on atrium.sadaani.com (static mirrors don't proxy the AI endpoint).");
        if (aiModel) { aiModel.textContent = "Demo mirror"; aiModel.classList.remove("is-live"); }
        return;
      }
      const data = await res.json().catch(() => ({}));
      if (!res.ok) {
        appendMsg("msg err", data.error?.message || data.error || `Request failed (${res.status}). Try again in a moment.`);
        return;
      }
      const rawReply = data.choices?.[0]?.message?.content || data.answer || data.reply || "";
      const reply = String(rawReply).replace(/<think>[\s\S]*?<\/think>/gi, "").trim() || "No response came back — try asking another way.";
      aiHistory.push({ role: "user", content: prompt }, { role: "assistant", content: reply });
      if (aiHistory.length > 20) aiHistory.splice(0, aiHistory.length - 20);
      appendMsg("msg a", reply, true);
    } catch {
      typing.remove();
      appendMsg("msg err", "Couldn't reach Atrium AI right now. Try again on atrium.sadaani.com.");
    } finally {
      aiBusy = false;
      if (aiInput) { aiInput.disabled = false; aiInput.focus({ preventScroll: true }); }
      if (aiSend) aiSend.disabled = false;
    }
  }

  aiForm?.addEventListener("submit", e => {
    e.preventDefault();
    sendChat(aiInput?.value);
  });
  $("#aiTabs")?.addEventListener("click", e => {
    const b = e.target.closest("button");
    if (!b || !b.dataset.prompt || aiBusy) return;
    $$("#aiTabs button").forEach(btn => btn.classList.toggle("is-active", btn === b));
    sendChat(b.dataset.prompt);
  });

  /* ───────────── Reveal ───────────── */
  ["grid3", "grid4", "bento", "appgrid", "mats", "stack"].forEach(c => $$("." + c).forEach(g => [...g.children].forEach((k, i) => k.style.setProperty("--d", (i * 0.06).toFixed(2) + "s"))));
  const rio = new IntersectionObserver(es => es.forEach(e => { if (e.isIntersecting) { e.target.classList.add("in"); rio.unobserve(e.target); } }), { threshold: .12, rootMargin: "0px 0px -6% 0px" });
  $$(".reveal").forEach(el => rio.observe(el));
  // stagger children of revealed grids
  $$(".grid3,.grid4,.bento,.appgrid,.mats,.stack").forEach(g => [...g.children].forEach(k => { k.classList.add("reveal"); rio.observe(k); }));

  /* ───────────── Hero (mixed: prism + aurora + sparse mesh + live OS command bar) ───────────── */
  const hero = $("#top"), heroPrism = $("#heroPrism"), heroRipple = $("#heroRipple"), heroCanvas = $("#heroFx");
  const cmdInput = $("#cmdInput"), cmdList = $("#cmdList"), cmdStatus = $("#cmdStatus");
  const heroWall = $(".hero__wall");
  const setStatus = (msg) => { if (cmdStatus) cmdStatus.textContent = msg; };

  if (hero) {
    let px = 0.5, py = 0.34, tx = 0.5, ty = 0.34, heroRaf = 0;
    const setHeroVars = () => {
      px += (tx - px) * 0.12;
      py += (ty - py) * 0.12;
      hero.style.setProperty("--hx", (px * 100).toFixed(2) + "%");
      hero.style.setProperty("--hy", (py * 100).toFixed(2) + "%");
      if (heroPrism) {
        heroPrism.style.setProperty("--ry", ((px - 0.5) * 24).toFixed(2) + "deg");
        heroPrism.style.setProperty("--rx", ((0.5 - py) * 20).toFixed(2) + "deg");
      }
      if (Math.abs(tx - px) > 0.001 || Math.abs(ty - py) > 0.001) heroRaf = requestAnimationFrame(setHeroVars);
      else heroRaf = 0;
    };
    hero.addEventListener("pointermove", e => {
      const r = hero.getBoundingClientRect();
      tx = Math.min(1, Math.max(0, (e.clientX - r.left) / Math.max(1, r.width)));
      ty = Math.min(1, Math.max(0, (e.clientY - r.top) / Math.max(1, r.height)));
      if (!heroRaf && !reduceMotion) heroRaf = requestAnimationFrame(setHeroVars);
    });
    hero.addEventListener("pointerleave", () => {
      tx = 0.5; ty = 0.34;
      if (!heroRaf && !reduceMotion) heroRaf = requestAnimationFrame(setHeroVars);
    });

    const PULSE_COLORS = ["56,189,248", "129,140,248", "192,132,252", "48,209,88", "251,146,60"];
    let pulseIdx = 0;
    heroPrism?.addEventListener("click", () => {
      if (heroRipple) { heroRipple.classList.remove("pop"); void heroRipple.offsetWidth; heroRipple.classList.add("pop"); }
      pulseIdx = (pulseIdx + 1) % PULSE_COLORS.length;
      hero.style.setProperty("--pcolor", PULSE_COLORS[pulseIdx]);
      showToast({ name: "Atrium OS v0.1", icon: "assistant", blurb: "A desktop with superpowers." });
      setStatus("✦ Accent light shifted — try the commands below.");
    });

    // Subtle scroll parallax for the real wallpaper backdrop
    if (heroWall && !reduceMotion) {
      let wyTick = false;
      addEventListener("scroll", () => {
        if (wyTick) return; wyTick = true;
        requestAnimationFrame(() => {
          heroWall.style.setProperty("--wy", Math.min(84, scrollY * 0.14).toFixed(1) + "px");
          wyTick = false;
        });
      }, { passive: true });
    }

    // Restrained ambient constellation reacting gently to pointer
    if (heroCanvas && !reduceMotion) {
      const ctx = heroCanvas.getContext("2d");
      let w = 0, h = 0, dpr = Math.min(2, devicePixelRatio || 1), pts = [], heroVisible = true;
      const resizeHeroFx = () => {
        const r = hero.getBoundingClientRect();
        w = r.width; h = r.height;
        heroCanvas.width = Math.max(1, Math.floor(w * dpr));
        heroCanvas.height = Math.max(1, Math.floor(h * dpr));
        ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
        const count = Math.min(24, Math.max(12, Math.floor(w / 58)));
        pts = Array.from({ length: count }, () => ({
          x: Math.random() * w, y: Math.random() * h,
          vx: (Math.random() - 0.5) * 0.24, vy: (Math.random() - 0.5) * 0.24,
          r: 1.1 + Math.random() * 1.3
        }));
      };
      resizeHeroFx();
      addEventListener("resize", resizeHeroFx);
      new IntersectionObserver(([e]) => { heroVisible = e.isIntersecting; }).observe(hero);

      const drawFx = () => {
        if (heroVisible) {
          ctx.clearRect(0, 0, w, h);
          const rgb = getComputedStyle(hero).getPropertyValue("--pcolor").trim() || "56,189,248";
          const mx = px * w, my = py * h;
          for (let i = 0; i < pts.length; i++) {
            const p = pts[i];
            p.x += p.vx; p.y += p.vy;
            if (p.x < 0 || p.x > w) p.vx *= -1;
            if (p.y < 0 || p.y > h) p.vy *= -1;
            const dx = mx - p.x, dy = my - p.y, md = Math.hypot(dx, dy);
            if (md < 170 && md > 1) { p.x += (dx / md) * 0.16; p.y += (dy / md) * 0.16; }
            ctx.beginPath();
            ctx.arc(p.x, p.y, p.r, 0, Math.PI * 2);
            ctx.fillStyle = `rgba(${rgb},${md < 190 ? 0.55 : 0.22})`;
            ctx.fill();
            for (let j = i + 1; j < pts.length; j++) {
              const q = pts[j], d = Math.hypot(p.x - q.x, p.y - q.y);
              if (d < 120) {
                ctx.beginPath();
                ctx.moveTo(p.x, p.y); ctx.lineTo(q.x, q.y);
                ctx.strokeStyle = `rgba(${rgb},${((1 - d / 120) * 0.13).toFixed(3)})`;
                ctx.lineWidth = 1;
                ctx.stroke();
              }
            }
          }
        }
        requestAnimationFrame(drawFx);
      };
      requestAnimationFrame(drawFx);
    }
  }

  // Real interactive command bar + superpower strip
  if (cmdInput && cmdList) {
    const cyclePreset = () => {
      const i = PRESETS.indexOf(mock?.dataset.preset || "signature");
      const next = PRESETS[(i + 1) % PRESETS.length];
      setSeg("preset", next, true);
      $("#desktop")?.scrollIntoView({ behavior: reduceMotion ? "auto" : "smooth" });
      setStatus(`✓ Switched desktop preset to ${next}`);
    };
    const QUICK_MAP = {
      launcher: () => { openPanel("launcher"); setStatus("✓ Opened Dynamic Island launcher"); },
      liquid: () => { setSeg("material", "liquid", true); $("#materials")?.scrollIntoView({ behavior: reduceMotion ? "auto" : "smooth" }); setStatus("✓ Enabled Liquid Glass surface"); },
      ai: () => { $("#ai")?.scrollIntoView({ behavior: reduceMotion ? "auto" : "smooth" }); setTimeout(() => $("#aiInput")?.focus({ preventScroll: true }), 420); setStatus("✓ Opened live Atrium AI chat"); },
      preset: cyclePreset,
      theme: () => { const next = root.dataset.theme === "light" ? "dark" : "light"; setTheme(next); setStatus(`✓ Switched to ${next} mode`); showToast({ name: "Appearance", icon: "settings", blurb: `Switched to ${next} mode.` }); }
    };

    const ACTIONS = [
      {
        label: () => root.dataset.theme === "light" ? "Switch to Dark mode" : "Switch to Light mode",
        hint: "Appearance", icon: "i-sun", keys: "theme dark light appearance mode",
        color: "251,146,60", run: QUICK_MAP.theme
      },
      {
        label: "Switch desktop to Hyprland Classic",
        hint: "Preset", icon: "i-terminal", keys: "hyprland tiling preset desktop bar",
        color: "48,209,88",
        run: () => { setSeg("preset", "hyprland", true); $("#desktop")?.scrollIntoView({ behavior: reduceMotion ? "auto" : "smooth" }); setStatus("✓ Applied Hyprland Classic preset"); }
      },
      {
        label: "Switch desktop to macOS",
        hint: "Preset", icon: "i-layers", keys: "macos dock notch preset desktop",
        color: "56,189,248",
        run: () => { setSeg("preset", "macos", true); $("#desktop")?.scrollIntoView({ behavior: reduceMotion ? "auto" : "smooth" }); setStatus("✓ Applied macOS preset"); }
      },
      {
        label: "Switch desktop to Windows",
        hint: "Preset", icon: "i-layers", keys: "windows taskbar preset desktop",
        color: "56,189,248",
        run: () => { setSeg("preset", "windows", true); $("#desktop")?.scrollIntoView({ behavior: reduceMotion ? "auto" : "smooth" }); setStatus("✓ Applied Windows preset"); }
      },
      {
        label: "Enable Liquid Glass surface",
        hint: "Material", icon: "i-image", keys: "liquid glass material blur refraction",
        color: "192,132,252", run: QUICK_MAP.liquid
      },
      {
        label: "Ask Atrium AI",
        hint: "Live chat", icon: "i-bolt", keys: "ai assistant chat sadaanbot ask",
        color: "129,140,248", run: QUICK_MAP.ai
      },
      {
        label: "Open Dynamic Island launcher",
        hint: "Ctrl K", icon: "i-search", keys: "island launcher menu super control",
        color: "56,189,248", run: QUICK_MAP.launcher
      },
      {
        label: () => isMuted ? "Unmute Dynamic Island audio" : "Mute Dynamic Island audio",
        hint: "Media", icon: "i-vol", keys: "music audio mute unmute sound all caps playlist",
        color: "129,140,248",
        run: () => { setMuted(!isMuted); setStatus(isMuted ? "✓ Audio muted" : "✓ Audio unmuted"); }
      },
      {
        label: "Download Atrium OS v0.1 ISO",
        hint: "4.46 GiB", icon: "i-arrow", keys: "download iso v0.1 install image r2",
        color: "48,209,88",
        run: () => { $("#download")?.scrollIntoView({ behavior: reduceMotion ? "auto" : "smooth" }); setStatus("✓ Jumped to Atrium OS v0.1 ISO download"); }
      },
      {
        label: "Switch to Atrium TVOS",
        hint: "Placeholder", icon: "i-layers", keys: "tvos tv living room switch",
        color: "192,132,252", run: () => { location.href = "tvos/"; }
      }
    ];

    $$("#heroPowers .power").forEach(btn => {
      const c = btn.dataset.color || "56,189,248";
      btn.style.setProperty("--pc", c);
      btn.addEventListener("pointerenter", () => { hero?.style.setProperty("--pcolor", c); btn.classList.add("is-lit"); });
      btn.addEventListener("pointerleave", () => btn.classList.remove("is-lit"));
      btn.addEventListener("click", () => {
        hero?.style.setProperty("--pcolor", c);
        QUICK_MAP[btn.dataset.act]?.();
        renderCmds();
      });
    });

    let filtered = ACTIONS.slice(), sel = 0;
    const renderCmds = () => {
      const q = cmdInput.value.trim().toLowerCase();
      filtered = ACTIONS.filter(a => {
        const lbl = typeof a.label === "function" ? a.label() : a.label;
        return !q || (lbl + " " + a.hint + " " + a.keys).toLowerCase().includes(q);
      });
      if (sel >= filtered.length) sel = Math.max(0, filtered.length - 1);
      cmdList.innerHTML = "";
      if (!filtered.length) {
        cmdList.innerHTML = `<li class="cmd__empty">No matching superpower for “${q.replace(/[<>&]/g, "")}”</li>`;
        return;
      }
      filtered.slice(0, 5).forEach((a, idx) => {
        const li = document.createElement("li");
        const b = document.createElement("button");
        b.type = "button";
        b.className = "cmd__item" + (idx === sel ? " is-sel" : "");
        b.setAttribute("role", "option");
        b.setAttribute("aria-selected", idx === sel);
        const lbl = typeof a.label === "function" ? a.label() : a.label;
        b.innerHTML = `<svg><use href="#${a.icon}"/></svg><span>${lbl}</span><small>${a.hint}</small>`;
        b.addEventListener("pointerenter", () => {
          sel = idx;
          if (a.color) hero?.style.setProperty("--pcolor", a.color);
          $$(".cmd__item", cmdList).forEach((el, k) => el.classList.toggle("is-sel", k === sel));
        });
        b.addEventListener("click", () => { a.run(); renderCmds(); });
        li.appendChild(b);
        cmdList.appendChild(li);
      });
    };
    cmdInput.addEventListener("input", () => { sel = 0; renderCmds(); });
    cmdInput.addEventListener("keydown", e => {
      const shown = Math.min(5, filtered.length);
      if (e.key === "ArrowDown" && shown) { e.preventDefault(); sel = (sel + 1) % shown; renderCmds(); }
      else if (e.key === "ArrowUp" && shown) { e.preventDefault(); sel = (sel - 1 + shown) % shown; renderCmds(); }
      else if (e.key === "Enter" && filtered[sel]) { e.preventDefault(); filtered[sel].run(); renderCmds(); }
    });
    renderCmds();
  }

  // Copy SHA-256 checksum
  $("#copySha")?.addEventListener("click", async () => {
    const sha = $("#isoSha")?.textContent?.trim();
    const btn = $("#copySha");
    if (!sha || !btn) return;
    try {
      await navigator.clipboard.writeText(sha);
      btn.textContent = "Copied";
      setTimeout(() => { btn.textContent = "Copy"; }, 1800);
    } catch {
      btn.textContent = "Select text";
    }
  });

  /* ───────────── init ───────────── */
  setTheme(root.dataset.theme, false);
  applySize();
  // gentle welcome toast once the page settles
  if (!reduceMotion) setTimeout(() => { if (mode === "idle" && scrollY < 200) showToast({ name: "Welcome to Atrium OS", icon: "assistant", blurb: "Press Ctrl K or tap the time to open the menu." }); }, 1800);
})();
