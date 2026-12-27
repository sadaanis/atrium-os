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
  const muteBtn = $("#npMute"), sumMute = $("#sumMute"), fabMute = $("#fabMute");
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
    [muteBtn, sumMute, fabMute].forEach(b => {
      if (!b) return;
      b.classList.toggle("is-muted", isMuted);
      b.setAttribute("aria-pressed", String(isMuted));
      b.setAttribute("aria-label", isMuted ? "Unmute background music" : "Mute background music");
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
      try {
        if (isMuted) ytPlayer.mute();
        else {
          ytPlayer.unMute();
          if (!userPaused && !ytPlaying) ytPlayer.playVideo();
        }
      } catch {}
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
  [muteBtn, sumMute, fabMute].forEach(b => b?.addEventListener("click", () => setMuted(!isMuted)));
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

  /* ───────────── Unified full-bleed hero desktop (drag anywhere to top, working dock apps, Store, sudo terminal) ───────────── */
  const hDesk = $("#hDesk"), hWins = $("#hWins"), hDock = $("#hDock"), hDockExtra = $("#hDockExtra"), hDockSep = $("#hDockSep");
  const hMatBtn = $("#hMatBtn"), hThemeBtn = $("#hThemeBtn"), hPal = $("#hPal"), hCmdOpen = $("#hCmdOpen"), hPalClose = $("#hPalClose");
  const cmdInput = $("#cmdInput"), cmdList = $("#cmdList"), cmdStatus = $("#cmdStatus");
  let renderCmds = null;

  const APP_WINDOWS = {
    terminal: "#hwTerm",
    assistant: "#hwNote",
    store: "#hwStore",
    photos: "#hwPhotos",
    notes: "#hwNotes",
    settings: "#hwSettings",
    pixelcraft: "#hwPixel",
    pulsewave: "#hwPulse",
    orbitdb: "#hwOrbit"
  };

  const STORE_APPS = [
    { id: "pixelcraft", name: "PixelCraft", desc: "Tiny 12×7 pixel canvas editor", glyph: "Px", bg: "linear-gradient(135deg,#0ea5e9,#6366f1)", size: "18 MB" },
    { id: "pulsewave",  name: "PulseWave",  desc: "WebAudio synth chord pad", glyph: "Pw", bg: "linear-gradient(135deg,#ec4899,#8b5cf6)", size: "11 MB" },
    { id: "orbitdb",    name: "OrbitDB",    desc: "Fast local SQL table inspector", glyph: "Db", bg: "linear-gradient(135deg,#10b981,#0284c7)", size: "24 MB" }
  ];

  let installedApps = [];
  try { installedApps = JSON.parse(localStorage.getItem("atrium-installed-apps") || "[]").filter(id => STORE_APPS.some(a => a.id === id)); } catch {}
  const saveInstalled = () => { try { localStorage.setItem("atrium-installed-apps", JSON.stringify(installedApps)); } catch {} };

  const bringFront = (el) => {
    if (!hDesk || !el) return;
    $$(".hwin", hDesk).forEach(w => w.classList.toggle("is-front", w === el));
  };
  const syncDockDots = () => {
    $$("[data-launch]").forEach(btn => {
      const w = $(APP_WINDOWS[btn.dataset.launch]);
      btn.classList.toggle("is-open", !!(w && !w.hidden));
    });
  };
  const openApp = (appId) => {
    const sel = APP_WINDOWS[appId];
    const win = sel && $(sel);
    if (!win) return false;
    win.hidden = false;
    bringFront(win);
    syncDockDots();
    if (appId === "terminal") setTimeout(() => $("#htermIn")?.focus({ preventScroll: true }), 40);
    if (appId === "notes") setTimeout(() => $("#hNotesArea")?.focus({ preventScroll: true }), 40);
    return true;
  };
  const closeApp = (win, keepDot = false) => {
    if (!win) return;
    win.classList.remove("is-max");
    win.hidden = true;
    const btn = $(`[data-launch="${win.dataset.app}"]`);
    if (btn) btn.classList.toggle("is-open", keepDot);
  };

  function renderDockExtras() {
    if (!hDockExtra || !hDockSep) return;
    hDockExtra.innerHTML = "";
    hDockSep.hidden = installedApps.length === 0;
    installedApps.forEach(id => {
      const app = STORE_APPS.find(a => a.id === id);
      if (!app) return;
      const b = document.createElement("button");
      b.type = "button";
      b.className = "hdock-item";
      b.dataset.launch = app.id;
      b.title = app.name;
      b.setAttribute("aria-label", `Open ${app.name}`);
      b.innerHTML = `<span class="hdock-glyph" style="background:${app.bg}">${app.glyph}</span>`;
      b.addEventListener("click", () => {
        if (hDesk?.dataset.layout !== "dock") setHLayout?.("dock");
        openApp(app.id);
      });
      hDockExtra.appendChild(b);
    });
    syncDockDots();
  }

  function installFakeApp(id, onDone) {
    if (installedApps.includes(id)) { onDone?.(true); return; }
    installedApps.push(id);
    saveInstalled();
    renderDockExtras();
    renderStore();
    const app = STORE_APPS.find(a => a.id === id);
    if (app) showToast({ name: "Atrium Store", icon: "store", blurb: `${app.name} installed — added to Dock.` });
    onDone?.(true);
  }
  function uninstallFakeApp(id) {
    installedApps = installedApps.filter(x => x !== id);
    saveInstalled();
    const w = $(APP_WINDOWS[id]);
    if (w) closeApp(w, false);
    renderDockExtras();
    renderStore();
  }

  function renderStore() {
    const list = $("#hstoreList");
    if (!list) return;
    list.innerHTML = "";
    STORE_APPS.forEach(app => {
      const inst = installedApps.includes(app.id);
      const row = document.createElement("div");
      row.className = "hs-app";
      row.innerHTML = `
        <span class="hs-app__ico" style="background:${app.bg}">${app.glyph}</span>
        <div class="hs-app__meta"><b>${app.name}</b><span>${app.desc} · ${app.size}</span></div>
        <div class="hs-app__acts"></div>`;
      const acts = $(".hs-app__acts", row);
      if (inst) {
        const openB = document.createElement("button");
        openB.type = "button"; openB.className = "hs-btn hs-btn--ghost"; openB.textContent = "Open";
        openB.addEventListener("click", () => openApp(app.id));
        const delB = document.createElement("button");
        delB.type = "button"; delB.className = "hs-btn hs-btn--del"; delB.textContent = "×"; delB.title = `Remove ${app.name}`;
        delB.addEventListener("click", () => uninstallFakeApp(app.id));
        acts.append(openB, delB);
      } else {
        const getB = document.createElement("button");
        getB.type = "button"; getB.className = "hs-btn"; getB.textContent = "Get";
        getB.addEventListener("click", async () => {
          getB.disabled = true;
          getB.textContent = "Fetching…";
          await wait(420);
          getB.textContent = "Installing…";
          await wait(520);
          installFakeApp(app.id);
          if (hDesk && hDesk.dataset.layout !== "dock") {
            hDesk.dataset.layout = "dock";
            $$("[data-hlayout]").forEach(b => b.classList.toggle("is-on", b.dataset.hlayout === "dock"));
          }
        });
        acts.appendChild(getB);
      }
      list.appendChild(row);
    });
  }

  let setHLayout = null;
  if (hDesk) {
    const syncHThemeBtn = () => { if (hThemeBtn) hThemeBtn.textContent = root.dataset.theme === "light" ? "Dark" : "Light"; };
    syncHThemeBtn();

    const topFade = $(".top-fade");
    const syncTopFade = () => topFade?.classList.toggle("is-on", scrollY > 60);
    syncTopFade();
    addEventListener("scroll", syncTopFade, { passive: true });
    if (!reduceMotion) {
      let hTick = false;
      const updateWall = () => {
        hDesk.style.setProperty("--wy", Math.min(80, Math.max(0, scrollY * 0.14)).toFixed(1) + "px");
        hTick = false;
      };
      addEventListener("scroll", () => { if (!hTick) { hTick = true; requestAnimationFrame(updateWall); } }, { passive: true });
    }

    const resetWindows = () => {
      $$(".hwin", hDesk).forEach(el => {
        el.classList.remove("is-max");
        el.style.left = el.style.top = el.style.right = el.style.bottom = el.style.width = el.style.height = "";
      });
    };

    setHLayout = (layout) => {
      resetWindows();
      if (layout === "tile") {
        $$(".hwin", hDesk).forEach(w => {
          if (w.id === "hwTerm" || w.id === "hwNote") {
            w.hidden = false;
            $(`[data-launch="${w.dataset.app}"]`)?.classList.add("is-open");
          } else if (!w.hidden) closeApp(w, true);
        });
      }
      hDesk.dataset.layout = layout;
      $$("[data-hlayout]").forEach(b => b.classList.toggle("is-on", b.dataset.hlayout === layout));
    };
    $$("[data-hlayout]").forEach(b => b.addEventListener("click", () => setHLayout(b.dataset.hlayout)));

    hMatBtn?.addEventListener("click", () => {
      const liquid = hDesk.dataset.mat === "liquid";
      hDesk.dataset.mat = liquid ? "glass" : "liquid";
      hMatBtn.classList.toggle("is-on", !liquid);
      hMatBtn.textContent = liquid ? "Liquid Glass" : "Frosted Glass";
    });
    hThemeBtn?.addEventListener("click", () => { setTheme(root.dataset.theme === "light" ? "dark" : "light"); syncHThemeBtn(); });

    // Dock launchers (built-in)
    $$("[data-launch]", hDock).forEach(btn => btn.addEventListener("click", () => openApp(btn.dataset.launch)));

    // Window focus & traffic-light controls
    $$(".hwin", hDesk).forEach(win => {
      win.addEventListener("pointerdown", () => bringFront(win));
      $$("[data-wact]", win).forEach(btn => btn.addEventListener("click", e => {
        e.stopPropagation();
        const act = btn.dataset.wact;
        if (act === "close") closeApp(win, false);
        else if (act === "min") closeApp(win, true);
        else if (act === "max") { bringFront(win); win.classList.toggle("is-max"); }
      }));
    });

    // Free dragging across the ENTIRE full-bleed hero desktop (all the way up right under the Dynamic Island!)
    $$("[data-drag]", hDesk).forEach(handle => {
      let armed = false, dragging = false, sx = 0, sy = 0, ox = 0, oy = 0, target = null, deskRect = null, winRect = null;
      const beginDrag = () => {
        if (!target) return;
        if (target.classList.contains("is-max")) {
          target.classList.remove("is-max");
          armed = false;
          return;
        }
        if (hDesk.dataset.layout === "tile") {
          hDesk.dataset.layout = "float";
          $$("[data-hlayout]").forEach(b => b.classList.toggle("is-on", b.dataset.hlayout === "float"));
        }
        deskRect = hDesk.getBoundingClientRect();
        winRect = target.getBoundingClientRect();
        ox = winRect.left - deskRect.left;
        oy = winRect.top - deskRect.top;
        target.style.left = ox + "px";
        target.style.top = oy + "px";
        target.style.right = "auto";
        target.style.bottom = "auto";
        target.style.width = winRect.width + "px";
        target.style.height = winRect.height + "px";
        dragging = true;
        target.classList.add("is-dragging");
      };
      handle.addEventListener("pointerdown", e => {
        if (e.target.closest("button")) return;
        if (window.innerWidth <= 860) return;
        if (e.button !== 0 && e.pointerType === "mouse") return;
        target = $("#" + handle.dataset.drag);
        if (!target) return;
        bringFront(target);
        sx = e.clientX; sy = e.clientY;
        armed = true; dragging = false;
        handle.setPointerCapture?.(e.pointerId);
      });
      handle.addEventListener("pointermove", e => {
        if (!armed || !target) return;
        if (!dragging) {
          if (Math.hypot(e.clientX - sx, e.clientY - sy) < 4) return;
          beginDrag();
          if (!dragging || !deskRect || !winRect) return;
        }
        const nx = Math.max(8, Math.min(deskRect.width - winRect.width - 8, ox + (e.clientX - sx)));
        // Clamp right below the fixed top Dynamic Island (y=14..58 -> 66px clearance)
        const ny = Math.max(66, Math.min(deskRect.height - winRect.height - 70, oy + (e.clientY - sy)));
        target.style.left = nx + "px";
        target.style.top = ny + "px";
      });
      const stop = () => { armed = false; if (!dragging) return; dragging = false; target?.classList.remove("is-dragging"); };
      handle.addEventListener("pointerup", stop);
      handle.addEventListener("pointercancel", stop);
    });

    // Quick buttons inside Atrium AI hero window
    $$("[data-hact]").forEach(btn => btn.addEventListener("click", () => {
      if (btn.dataset.hact === "tile") setHLayout(hDesk.dataset.layout === "tile" ? "float" : "tile");
      else if (btn.dataset.hact === "store") openApp("store");
      else if (btn.dataset.hact === "ai") {
        $("#ai")?.scrollIntoView({ behavior: reduceMotion ? "auto" : "smooth" });
        setTimeout(() => $("#aiInput")?.focus({ preventScroll: true }), 420);
      }
    }));

    // Photos wallpaper picker
    const setHeroWall = (url) => {
      $$(".hdesk__wall", hDesk).forEach(w => { w.style.backgroundImage = url ? `url(${url})` : ""; w.style.opacity = url ? "1" : ""; });
    };
    $$(".hp-thumb").forEach(btn => btn.addEventListener("click", () => setHeroWall(btn.dataset.wall)));
    $("#hWallReset")?.addEventListener("click", () => setHeroWall(""));

    // Notes scratchpad persistence
    const notesArea = $("#hNotesArea");
    if (notesArea) {
      try { notesArea.value = localStorage.getItem("atrium-hero-notes") || "Welcome to Atrium OS v0.1\n\n- Drag any window all the way to the top\n- Open Store in Dock to install fake apps\n- Try `sudo pacman -Syu` in Terminal\n"; } catch {}
      notesArea.addEventListener("input", () => { try { localStorage.setItem("atrium-hero-notes", notesArea.value); } catch {} });
    }

    // Settings window buttons
    $$("[data-hset]").forEach(btn => btn.addEventListener("click", () => {
      const a = btn.dataset.hset;
      if (a === "dark" || a === "light") { setTheme(a); syncHThemeBtn(); }
      else if (a === "glass" || a === "liquid") {
        hDesk.dataset.mat = a;
        if (hMatBtn) { hMatBtn.classList.toggle("is-on", a === "liquid"); hMatBtn.textContent = a === "liquid" ? "Frosted Glass" : "Liquid Glass"; }
      } else if (a === "float" || a === "tile" || a === "dock") setHLayout(a);
      else if (a === "reset") { setHeroWall(""); setHLayout("float"); }
    }));

    // Fake app 1: PixelCraft (12×7 interactive pixel canvas)
    const pixGrid = $("#hpixGrid");
    if (pixGrid) {
      let pixColor = "#38bdf8";
      $$(".hpix-sw").forEach(sw => sw.addEventListener("click", () => {
        pixColor = sw.dataset.c;
        $$(".hpix-sw").forEach(x => x.classList.toggle("is-on", x === sw));
      }));
      for (let i = 0; i < 84; i++) {
        const c = document.createElement("button");
        c.type = "button"; c.className = "hpix-cell"; c.setAttribute("aria-label", `Pixel ${i + 1}`);
        c.addEventListener("click", () => { c.style.background = c.dataset.on ? "" : pixColor; c.dataset.on = c.dataset.on ? "" : "1"; });
        pixGrid.appendChild(c);
      }
      $("#hpixClear")?.addEventListener("click", () => $$(".hpix-cell", pixGrid).forEach(c => { c.style.background = ""; c.dataset.on = ""; }));
    }

    // Fake app 2: PulseWave (gentle WebAudio synth)
    let actx = null;
    $$("#hpulsePads button").forEach(pad => pad.addEventListener("click", () => {
      try {
        actx = actx || new (window.AudioContext || window.webkitAudioContext)();
        const o = actx.createOscillator(), g = actx.createGain();
        o.type = "sine"; o.frequency.value = parseFloat(pad.dataset.freq) || 440;
        g.gain.setValueAtTime(0.08, actx.currentTime);
        g.gain.exponentialRampToValueAtTime(0.0001, actx.currentTime + 0.45);
        o.connect(g); g.connect(actx.destination); o.start(); o.stop(actx.currentTime + 0.46);
      } catch {}
      pad.classList.add("hit"); setTimeout(() => pad.classList.remove("hit"), 180);
      $$("#hpulseViz i").forEach(bar => { bar.style.height = (25 + Math.random() * 75).toFixed(0) + "%"; });
      setTimeout(() => $$("#hpulseViz i").forEach(bar => { bar.style.height = "22%"; }), 380);
    }));

    // Fake app 3: OrbitDB (SQL table viewer)
    const DB_ROWS = [
      ["1", "quickshell-git", "shell", "installed"],
      ["2", "hyprland", "compositor", "installed"],
      ["3", "libjamesdsp", "audio", "running"],
      ["4", "anid-sysd", "daemon", "running"],
      ["5", "waydroid", "mam", "deferred"],
      ["6", "wine-staging", "wam", "deferred"]
    ];
    const renderOrbit = (shuffle = false) => {
      const tb = $("#horbitRows"); if (!tb) return;
      const rows = shuffle ? DB_ROWS.slice().sort(() => Math.random() - 0.5).slice(0, 4) : DB_ROWS.slice(0, 4);
      tb.innerHTML = rows.map(r => `<tr><td>${r[0]}</td><td>${r[1]}</td><td>${r[2]}</td><td>${r[3]}</td></tr>`).join("");
    };
    renderOrbit(false);
    $("#horbitRun")?.addEventListener("click", () => renderOrbit(true));

    renderDockExtras();
    renderStore();
    new MutationObserver(syncHThemeBtn).observe(root, { attributes: true, attributeFilter: ["data-theme"] });
  }

  /* ───────────── Interactive fake Linux Terminal (requires sudo, password: superpowers) ───────────── */
  const tBody = $("#htermBody"), tOut = $("#htermOut"), tForm = $("#htermForm"), tPrompt = $("#htermPrompt"), tIn = $("#htermIn");
  if (tBody && tOut && tForm && tIn && tPrompt) {
    let cwd = "~", sudoUntil = 0, awaitingSudo = null, cmdHist = [], hIdx = 0;
    const FS = {
      "~": { dirs: ["Documents", "Pictures", "Downloads"], files: { "README.md": "Atrium OS v0.1\nArch / CachyOS · Hyprland · Quickshell · Dynamic Island", "notes.md": "- Try: sudo pacman -Syu\n- Try: open store\n- Try: neofetch" } },
      "~/Documents": { dirs: [], files: { "roadmap.txt": "v0.1: Dynamic Island, Liquid Glass, local AI, LAM/WAM/MAM/DAM" } },
      "~/Pictures": { dirs: [], files: { "2026-12-27-191000_atrium.png": "[binary PNG — 1920x1080]", "wall-dark.webp": "[wallpaper asset]" } },
      "~/Downloads": { dirs: [], files: { "AtriumOS-v0.1-x86_64.iso": "4.46 GiB (verified via R2)" } },
      "/etc": { dirs: [], files: { "os-release": "NAME=\"Atrium OS\"\nPRETTY_NAME=\"Atrium OS v0.1 (x86_64)\"\nID=atrium\nHOME_URL=\"https://atrium.sadaani.com\"" } }
    };
    const scrollTerm = () => { tBody.scrollTop = tBody.scrollHeight; };
    const tPrint = (text, cls = "") => {
      const p = document.createElement("p");
      if (cls) p.className = cls;
      p.textContent = text;
      tOut.appendChild(p);
      scrollTerm();
    };
    const tPromptText = () => awaitingSudo ? "[sudo] password for atrium:" : `${cwd} $`;
    const syncPrompt = () => {
      tPrompt.textContent = tPromptText();
      tIn.type = awaitingSudo ? "password" : "text";
    };
    tBody.addEventListener("click", () => tIn.focus({ preventScroll: true }));

    async function execCmd(rawInput, asRoot = false) {
      const line = rawInput.trim();
      if (!line) return;
      const parts = line.split(/\s+/);
      const cmd = parts[0], args = parts.slice(1), rest = args.join(" ");

      const NEEDS_SUDO = new Set(["pacman", "systemctl", "snapper", "btrfs", "dmesg", "reboot", "poweroff", "shutdown", "mount", "mkfs", "apt", "dnf"]);
      if (!asRoot && (NEEDS_SUDO.has(cmd) || (cmd === "cat" && rest.includes("shadow")) || (cmd === "rm" && rest.includes("-rf /")))) {
        tPrint(`atrium: ${cmd}: Permission denied — try: sudo ${line}`, "hterm__err");
        return;
      }

      switch (cmd) {
        case "help":
          tPrint("Commands: ls, cd, pwd, cat, echo, uname -a, whoami, hostname, date, uptime, free -h, df -h, ps, neofetch, atrium status, history, open <app>, theme <dark|light>, float, tile, dock, clear, exit");
          tPrint("Admin (sudo): sudo pacman -Syu, sudo pacman -S <pixelcraft|pulsewave|orbitdb>, sudo systemctl status, sudo snapper list, sudo dmesg, sudo ip a, sudo cat /etc/shadow, sudo whoami");
          tPrint("Hint: sudo password is `superpowers`.", "hterm__dim");
          break;
        case "clear": tOut.innerHTML = ""; break;
        case "whoami": tPrint(asRoot ? "root" : "atrium"); break;
        case "hostname": tPrint("atrium-v01"); break;
        case "pwd": tPrint(cwd === "~" ? "/home/atrium" : cwd.replace(/^~/, "/home/atrium")); break;
        case "date": tPrint(new Date().toString()); break;
        case "uptime": tPrint("19:21:08 up 2 days,  4:17,  1 user,  load average: 0.14, 0.18, 0.11"); break;
        case "uname": tPrint(args.includes("-a") ? "Linux atrium-v01 6.18.64-1-lts #1 SMP PREEMPT_DYNAMIC x86_64 GNU/Linux" : "Linux"); break;
        case "echo": tPrint(rest); break;
        case "history": tPrint(cmdHist.map((c, i) => `  ${i + 1}  ${c}`).join("\n")); break;
        case "free": tPrint("              total   used   free  available\nMem:          15.4Gi 1.42Gi 11.8Gi     13.2Gi\nSwap:          4.0Gi    0B   4.0Gi"); break;
        case "df": tPrint("Filesystem      Size  Used Avail Use% Mounted on\n/dev/nvme0n1p2  240G   14G  224G   6% /"); break;
        case "ps": tPrint("  PID TTY          TIME CMD\n  412 ?        00:00:09 Hyprland\n  488 ?        00:00:14 quickshell\n  502 ?        00:00:02 anid-sysd\n  530 ?        00:00:01 atrium-jdspd"); break;
        case "ls": {
          const dir = FS[cwd] || FS["~"];
          const showAll = args.some(a => a.includes("a"));
          const items = [...(showAll ? [".", ".."] : []), ...dir.dirs.map(d => d + "/"), ...Object.keys(dir.files)];
          tPrint(items.join("  "));
          break;
        }
        case "cd": {
          if (!rest || rest === "~") cwd = "~";
          else if (rest === "..") cwd = cwd.includes("/") ? cwd.slice(0, cwd.lastIndexOf("/")) || "~" : "~";
          else if (rest === "/etc") cwd = "/etc";
          else {
            const target = cwd === "~" ? `~/${rest.replace(/\/$/, "")}` : `${cwd}/${rest.replace(/\/$/, "")}`;
            if (FS[target]) cwd = target;
            else tPrint(`cd: no such file or directory: ${rest}`, "hterm__err");
          }
          break;
        }
        case "cat": {
          if (!rest) { tPrint("cat: missing file operand", "hterm__err"); break; }
          if (rest === "/etc/shadow" && asRoot) { tPrint("root:$y$j9T$atrium...redacted...:20450:0:99999:7:::\natrium:$y$j9T$superpowers...:20450:0:99999:7:::"); break; }
          if (rest === "/etc/os-release") { tPrint(FS["/etc"].files["os-release"]); break; }
          const dir = FS[cwd] || FS["~"];
          if (dir.files[rest]) tPrint(dir.files[rest]);
          else tPrint(`cat: ${rest}: No such file or directory`, "hterm__err");
          break;
        }
        case "neofetch":
        case "fastfetch":
          tPrint("   /\\     atrium@atrium-v01\n  /  \\    -----------------\n / /\\ \\   OS: Atrium OS v0.1 x86_64\n/______\\  Kernel: 6.18.64-1-lts\n          Shell: Quickshell (Qt 6.12)\n          WM: Hyprland 0.57 (Lua)\n          Memory: 1.42 GiB / 15.4 GiB");
          break;
        case "atrium":
          tPrint(rest === "status" || !rest ? "shell: Quickshell · Qt 6.12\ncompositor: Hyprland 0.57 (Lua)\naudio: libjamesdsp headless\nmemory: 1.42 GiB idle\nsnapshots: Btrfs + Limine ready" : `atrium: unknown subcommand '${rest}'`);
          break;
        case "open":
          if (!rest) { tPrint("usage: open <store|photos|notes|settings|ai|pixelcraft|pulsewave|orbitdb>", "hterm__dim"); break; }
          const key = rest.toLowerCase() === "ai" ? "assistant" : rest.toLowerCase();
          if (APP_WINDOWS[key]) {
            if (STORE_APPS.some(a => a.id === key) && !installedApps.includes(key)) tPrint(`${key} is not installed. Run: sudo pacman -S ${key}`, "hterm__err");
            else { openApp(key); tPrint(`Launched ${key}.`, "hterm__ok"); }
          } else tPrint(`open: unknown app '${rest}'`, "hterm__err");
          break;
        case "theme":
          if (rest === "dark" || rest === "light") { setTheme(rest); tPrint(`Theme set to ${rest}.`, "hterm__ok"); }
          else tPrint("usage: theme <dark|light>", "hterm__dim");
          break;
        case "tile": case "float": case "dock": setHLayout?.(cmd); tPrint(`Layout -> ${cmd}`, "hterm__ok"); break;
        case "exit": closeApp($("#hwTerm"), false); break;
        case "apt": tPrint("Atrium OS is Arch-based. Try: sudo pacman -Syu", "hterm__dim"); break;
        case "pacman": {
          if (args[0] === "-Syu" || args[0] === "-Sy") {
            tPrint(":: Synchronizing package databases...\n core is up to date\n extra is up to date\n atrium-os   142.4 KiB  1.8 MiB/s 00:00\n:: Starting full system upgrade...\n there is nothing to do", "hterm__ok");
          } else if (args[0] === "-S" && args[1]) {
            const pkg = args[1].toLowerCase();
            if (STORE_APPS.some(a => a.id === pkg)) {
              tPrint(`resolving dependencies...\n:: Downloading ${pkg}-0.1.0-1-x86_64.pkg.tar.zst...`);
              await wait(400);
              installFakeApp(pkg);
              if (hDesk && hDesk.dataset.layout !== "dock") { hDesk.dataset.layout = "dock"; $$("[data-hlayout]").forEach(b => b.classList.toggle("is-on", b.dataset.hlayout === "dock")); }
              tPrint(`installing ${pkg}... done (added to Dock).`, "hterm__ok");
            } else {
              tPrint(`resolving dependencies...\n:: Installing ${pkg} (simulated)...\n done.`, "hterm__ok");
            }
          } else tPrint("usage: sudo pacman -Syu | -S <pkg>", "hterm__dim");
          break;
        }
        case "systemctl":
          tPrint("● quickshell.service - Atrium OS Shell (active: running)\n● atrium-jdspd.service - Headless Audio DSP (active: running)\n● anidos-deferred-apps.service - Deferred Downloader (enabled)");
          break;
        case "snapper":
          tPrint("  # | Type   | Date                | Description\n----+--------+---------------------+--------------------\n  0 | single | 2026-12-27 12:00:00 | current\n 14 | pre    | 2026-12-27 18:10:02 | Atrium OS v0.1 base");
          break;
        case "dmesg": tPrint("[    0.000000] Linux version 6.18.64-1-lts (atrium@builder)\n[    1.842110] hyprland: Wayland compositor initialized\n[    2.104920] atrium-jdspd: DSP engine attached (17 MB RSS)"); break;
        case "ip": tPrint("2: wlan0: <BROADCAST,MULTICAST,UP>\n    inet 192.168.1.42/24 brd 192.168.1.255 scope global wlan0"); break;
        case "rm":
          if (rest.includes("-rf /")) tPrint("Nice try. Atrium OS superpowers declined to erase the universe.", "hterm__ok");
          else tPrint("rm: simulated sandbox — nothing deleted.", "hterm__dim");
          break;
        case "reboot": case "poweroff": case "shutdown":
          tPrint("Simulating quick shell reload…", "hterm__ok");
          await wait(600);
          setHLayout?.("float");
          tPrint("Welcome back to Atrium OS v0.1.", "hterm__ok");
          break;
        default:
          tPrint(`zsh: command not found: ${cmd} (type 'help')`, "hterm__err");
      }
    }

    tForm.addEventListener("submit", async e => {
      e.preventDefault();
      const val = tIn.value;
      tIn.value = "";
      if (awaitingSudo) {
        tPrint(`[sudo] password for atrium: ********`);
        if (val === "superpowers") {
          sudoUntil = Date.now() + 120000;
          const cmd = awaitingSudo; awaitingSudo = null; syncPrompt();
          await execCmd(cmd, true);
        } else {
          tPrint("Sorry, try again.", "hterm__err");
          awaitingSudo = null; syncPrompt();
        }
        return;
      }
      const line = val.trim();
      if (!line) return;
      cmdHist.push(line); hIdx = cmdHist.length;
      tPrint(`${cwd} $ ${line}`, "c");
      if (line.startsWith("sudo ")) {
        const sub = line.slice(5).trim();
        if (Date.now() < sudoUntil) await execCmd(sub, true);
        else { awaitingSudo = sub; syncPrompt(); }
      } else if (line === "sudo") {
        tPrint("usage: sudo <command>", "hterm__dim");
      } else {
        await execCmd(line, false);
      }
    });

    tIn.addEventListener("keydown", e => {
      if (awaitingSudo) return;
      if (e.key === "ArrowUp" && cmdHist.length) { e.preventDefault(); hIdx = Math.max(0, hIdx - 1); tIn.value = cmdHist[hIdx] || ""; }
      else if (e.key === "ArrowDown" && cmdHist.length) { e.preventDefault(); hIdx = Math.min(cmdHist.length, hIdx + 1); tIn.value = cmdHist[hIdx] || ""; }
      else if (e.key === "Tab") {
        e.preventDefault();
        const cmds = ["help", "clear", "ls", "cd", "pwd", "cat", "neofetch", "atrium status", "open store", "open photos", "open notes", "open settings", "sudo pacman -Syu", "sudo pacman -S pixelcraft", "sudo pacman -S pulsewave", "sudo pacman -S orbitdb", "sudo snapper list", "theme light", "theme dark", "tile", "dock", "float"];
        const hit = cmds.find(c => c.startsWith(tIn.value));
        if (hit) tIn.value = hit;
      }
    });
    syncPrompt();
  }

  const openHPal = () => {
    if (!hPal) return;
    hPal.hidden = false;
    setTimeout(() => cmdInput?.focus({ preventScroll: true }), 20);
    renderCmds?.();
  };
  const closeHPal = () => { if (hPal) hPal.hidden = true; };
  hCmdOpen?.addEventListener("click", openHPal);
  hPalClose?.addEventListener("click", closeHPal);
  hPal?.addEventListener("click", e => { if (e.target === hPal) closeHPal(); });
  addEventListener("keydown", e => { if (e.key === "Escape" && hPal && !hPal.hidden) closeHPal(); });

  if (cmdInput && cmdList) {
    const setStatus = (msg) => { if (cmdStatus) cmdStatus.textContent = msg; };
    const ACTIONS = [
      { label: () => root.dataset.theme === "light" ? "Switch to Dark mode" : "Switch to Light mode", hint: "Appearance", icon: "i-sun", keys: "theme dark light appearance mode",
        run: () => { const next = root.dataset.theme === "light" ? "dark" : "light"; setTheme(next); closeHPal(); showToast({ name: "Appearance", icon: "settings", blurb: `Switched to ${next} mode.` }); } },
      { label: "Open Atrium Store (install apps)", hint: "App", icon: "i-layers", keys: "store install pixelcraft pulsewave orbitdb apps",
        run: () => { closeHPal(); openApp("store"); } },
      { label: "Open interactive Terminal", hint: "sudo", icon: "i-terminal", keys: "terminal shell sudo command superpowers",
        run: () => { closeHPal(); openApp("terminal"); } },
      { label: "Tile hero windows (Hyprland split)", hint: "Layout", icon: "i-terminal", keys: "tile split hyprland layout snap",
        run: () => { closeHPal(); setHLayout?.("tile"); } },
      { label: "Show interactive Dock", hint: "Layout", icon: "i-layers", keys: "dock macos apps",
        run: () => { closeHPal(); setHLayout?.("dock"); } },
      { label: "Enable Liquid Glass surface", hint: "Material", icon: "i-image", keys: "liquid glass material blur refraction",
        run: () => { if (hDesk) hDesk.dataset.mat = "liquid"; if (hMatBtn) { hMatBtn.classList.add("is-on"); hMatBtn.textContent = "Frosted Glass"; } setSeg("material", "liquid", true); closeHPal(); } },
      { label: "Ask Atrium AI", hint: "Live chat", icon: "i-bolt", keys: "ai assistant chat ask",
        run: () => { closeHPal(); $("#ai")?.scrollIntoView({ behavior: reduceMotion ? "auto" : "smooth" }); setTimeout(() => $("#aiInput")?.focus({ preventScroll: true }), 420); } },
      { label: () => isMuted ? "Unmute Dynamic Island audio" : "Mute Dynamic Island audio", hint: "Media", icon: "i-vol", keys: "music audio mute unmute sound playlist",
        run: () => { setMuted(!isMuted); setStatus(isMuted ? "Audio muted" : "Audio unmuted"); } },
      { label: "Download Atrium OS v0.1 ISO", hint: "4.46 GiB", icon: "i-arrow", keys: "download iso v0.1 install image r2",
        run: () => { closeHPal(); $("#download")?.scrollIntoView({ behavior: reduceMotion ? "auto" : "smooth" }); } },
      { label: "Switch to Atrium TVOS", hint: "TVOS", icon: "i-layers", keys: "tvos tv living room switch",
        run: () => { location.href = "tvos/"; } },
      { label: "Open Documentation", hint: "Guides", icon: "i-terminal", keys: "docs documentation arch impasto wiki shortcuts install help",
        run: () => { location.href = "docs/"; } }
    ];

    let filtered = ACTIONS.slice(), sel = 0;
    renderCmds = () => {
      const q = cmdInput.value.trim().toLowerCase();
      filtered = ACTIONS.filter(a => {
        const lbl = typeof a.label === "function" ? a.label() : a.label;
        return !q || (lbl + " " + a.hint + " " + a.keys).toLowerCase().includes(q);
      });
      if (sel >= filtered.length) sel = Math.max(0, filtered.length - 1);
      cmdList.innerHTML = "";
      if (!filtered.length) { cmdList.innerHTML = `<li class="cmd__empty">No match for “${q.replace(/[<>&]/g, "")}”</li>`; return; }
      filtered.slice(0, 6).forEach((a, idx) => {
        const li = document.createElement("li");
        const b = document.createElement("button");
        b.type = "button";
        b.className = "cmd__item" + (idx === sel ? " is-sel" : "");
        b.setAttribute("role", "option");
        b.setAttribute("aria-selected", idx === sel);
        const lbl = typeof a.label === "function" ? a.label() : a.label;
        b.innerHTML = `<svg><use href="#${a.icon}"/></svg><span>${lbl}</span><small>${a.hint}</small>`;
        b.addEventListener("pointerenter", () => { sel = idx; $$(".cmd__item", cmdList).forEach((el, k) => el.classList.toggle("is-sel", k === sel)); });
        b.addEventListener("click", () => { a.run(); renderCmds(); });
        li.appendChild(b);
        cmdList.appendChild(li);
      });
    };
    cmdInput.addEventListener("input", () => { sel = 0; renderCmds(); });
    cmdInput.addEventListener("keydown", e => {
      const shown = Math.min(6, filtered.length);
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
