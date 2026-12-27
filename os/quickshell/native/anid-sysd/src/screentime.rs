// Native ScreenTime Recorder (`screentime.py record` replacement)
// Keeps a 1.9 MiB native footprint instead of a 10.7 MiB Python interpreter for 24/7 focus tracking.

use crate::crypto::json_escape;
use std::collections::{BTreeMap, HashMap};
use std::env;
use std::fs::{self, OpenOptions};
use std::io::Write;
use std::os::unix::io::AsRawFd;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

extern "C" {
    fn flock(fd: i32, operation: i32) -> i32;
    fn select(
        nfds: i32,
        readfds: *mut libc_fd_set,
        writefds: *mut libc_fd_set,
        errorfds: *mut libc_fd_set,
        timeout: *mut timeval,
    ) -> i32;
    fn read(fd: i32, buf: *mut u8, count: usize) -> isize;
    fn localtime_r(timep: *const i64, result: *mut tm) -> *mut tm;
    fn mktime(tm: *mut tm) -> i64;
}

#[repr(C)]
struct libc_fd_set {
    fds_bits: [u64; 16],
}

#[repr(C)]
struct timeval {
    tv_sec: i64,
    tv_usec: i64,
}

#[repr(C)]
#[derive(Clone, Copy, Default)]
struct tm {
    tm_sec: i32,
    tm_min: i32,
    tm_hour: i32,
    tm_mday: i32,
    tm_mon: i32,
    tm_year: i32,
    tm_wday: i32,
    tm_yday: i32,
    tm_isdst: i32,
    tm_gmtoff: i64,
    tm_zone: *const i8,
}

const LOCK_EX: i32 = 2;
const CHECKPOINT_SECS: f64 = 300.0;
const TICK_SECS: i64 = 30;
const GAP_SECS: f64 = 75.0;

fn screentime_dir() -> PathBuf {
    if let Ok(d) = env::var("XDG_STATE_HOME") {
        if !d.is_empty() {
            let p = PathBuf::from(d).join("quickshell/screentime");
            let _ = fs::create_dir_all(&p);
            return p;
        }
    }
    let home = env::var("HOME").unwrap_or_else(|_| "/home/sadman".to_string());
    let p = Path::new(&home).join(".local/state/quickshell/screentime");
    let _ = fs::create_dir_all(&p);
    p
}

fn now_secs() -> f64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs_f64()
}

fn date_iso(epoch_secs: f64) -> String {
    let t = epoch_secs as i64;
    let mut out = tm::default();
    unsafe {
        localtime_r(&t, &mut out);
    }
    format!(
        "{:04}-{:02}-{:02}",
        out.tm_year + 1900,
        out.tm_mon + 1,
        out.tm_mday
    )
}

fn midnight_after(epoch_secs: f64) -> f64 {
    let t = epoch_secs as i64;
    let mut out = tm::default();
    unsafe {
        localtime_r(&t, &mut out);
    }
    out.tm_hour = 0;
    out.tm_min = 0;
    out.tm_sec = 0;
    out.tm_mday += 1;
    out.tm_isdst = -1;
    let next = unsafe { mktime(&mut out) };
    if next > t {
        next as f64
    } else {
        epoch_secs + 86400.0
    }
}

fn clean_text(s: &str) -> String {
    let joined = s
        .replace('\t', " ")
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ");
    joined.chars().take(120).collect()
}

struct Recorder {
    dir: PathBuf,
    window: String,
    away: bool,
    start: Option<f64>,
    last_tick: f64,
}

impl Recorder {
    fn new() -> Self {
        Self {
            dir: screentime_dir(),
            window: String::new(),
            away: false,
            start: None,
            last_tick: now_secs(),
        }
    }

    fn append(&self, moment: f64, line: &str) {
        let target = self.dir.join(format!("{}.tsv", date_iso(moment)));
        if let Ok(mut f) = OpenOptions::new().create(true).append(true).open(target) {
            unsafe {
                flock(f.as_raw_fd(), LOCK_EX);
            }
            let _ = writeln!(f, "{}", line);
        }
    }

    fn close_span(&mut self, end: f64) {
        let Some(mut start) = self.start.take() else {
            return;
        };
        while end - start >= 1.0 {
            let stop = end.min(midnight_after(start));
            if stop - start >= 1.0 {
                self.append(
                    start,
                    &format!("s\t{:.0}\t{:.0}\t{}", start, stop, self.window),
                );
            }
            start = stop;
        }
    }

    fn open_span(&mut self, moment: f64) {
        if !self.away && self.start.is_none() && !self.window.is_empty() {
            self.start = Some(moment);
        }
    }

    fn handle_line(&mut self, line: &str) {
        let now = now_secs();
        let trimmed = line.trim_end_matches(&['\r', '\n'][..]);
        let (verb, rest) = trimmed.split_once(' ').unwrap_or((trimmed, ""));
        match verb {
            "focus" => {
                let cleaned = clean_text(rest);
                if cleaned != self.window {
                    self.close_span(now);
                    self.window = cleaned;
                    self.open_span(now);
                }
            }
            "away" => {
                self.close_span(now);
                self.away = true;
            }
            "back" => {
                self.away = false;
                self.open_span(now);
            }
            "unlock" => {
                self.append(now, &format!("u\t{:.0}", now));
            }
            "notify" => {
                self.append(now, &format!("n\t{:.0}\t{}", now, clean_text(rest)));
            }
            _ => {}
        }
    }

    fn tick(&mut self) {
        let now = now_secs();
        if now - self.last_tick > GAP_SECS && self.start.is_some() {
            let last = self.last_tick;
            self.close_span(last);
            self.open_span(now);
        } else if let Some(s) = self.start {
            if now - s >= CHECKPOINT_SECS {
                self.close_span(now);
                self.open_span(now);
            }
        }
        self.last_tick = now;
    }
}

fn record_loop() {
    let mut rec = Recorder::new();
    let mut pending = Vec::with_capacity(512);
    let mut buf = [0u8; 4096];

    loop {
        let mut fds = libc_fd_set { fds_bits: [0; 16] };
        fds.fds_bits[0] = 1; // fd 0 (stdin)
        let mut tv = timeval {
            tv_sec: TICK_SECS,
            tv_usec: 0,
        };
        let ready = unsafe {
            select(
                1,
                &mut fds,
                std::ptr::null_mut(),
                std::ptr::null_mut(),
                &mut tv,
            )
        };
        rec.tick();
        if ready <= 0 {
            continue;
        }
        let n = unsafe { read(0, buf.as_mut_ptr(), buf.len()) };
        if n <= 0 {
            rec.close_span(now_secs());
            break;
        }
        pending.extend_from_slice(&buf[..n as usize]);
        while let Some(pos) = pending.iter().position(|&b| b == b'\n') {
            let line_bytes: Vec<u8> = pending.drain(..=pos).collect();
            let line = String::from_utf8_lossy(&line_bytes);
            rec.handle_line(&line);
        }
    }
}

// ── NATIVE RUST SCREENTIME REPORTER (`report` & `summary`) ───────────────────

const JOIN_SECS: f64 = 10.0;

#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Debug)]
struct Ymd {
    y: i32,
    m: u32,
    d: u32,
}

fn is_leap(y: i32) -> bool {
    (y % 4 == 0 && y % 100 != 0) || y % 400 == 0
}

fn days_in_month(y: i32, m: u32) -> u32 {
    match m {
        1 | 3 | 5 | 7 | 8 | 10 | 12 => 31,
        4 | 6 | 9 | 11 => 30,
        2 => if is_leap(y) { 29 } else { 28 },
        _ => 30,
    }
}

impl Ymd {
    fn parse(s: &str) -> Option<Self> {
        let mut it = s.trim().split('-');
        let y: i32 = it.next()?.parse().ok()?;
        let m: u32 = it.next()?.parse().ok()?;
        let d: u32 = it.next()?.parse().ok()?;
        if !(1..=12).contains(&m) || d < 1 || d > days_in_month(y, m) || it.next().is_some() {
            return None;
        }
        Some(Self { y, m, d })
    }

    fn fmt(self) -> String {
        format!("{:04}-{:02}-{:02}", self.y, self.m, self.d)
    }

    fn to_days(self) -> i64 {
        // Howard Hinnant civil-from/to-days algorithm
        let y = self.y as i64 - if self.m <= 2 { 1 } else { 0 };
        let era = if y >= 0 { y } else { y - 399 } / 400;
        let yoe = (y - era * 400) as u64;
        let m = self.m as u64;
        let d = self.d as u64;
        let doy = (153 * (if m > 2 { m - 3 } else { m + 9 }) + 2) / 5 + d - 1;
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
        era * 146097 + doe as i64 - 719468
    }

    fn from_days(z: i64) -> Self {
        let z = z + 719468;
        let era = if z >= 0 { z } else { z - 146096 } / 146097;
        let doe = (z - era * 146097) as u64;
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
        let y = yoe as i64 + era * 400;
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
        let mp = (5 * doy + 2) / 153;
        let d = doy - (153 * mp + 2) / 5 + 1;
        let m = if mp < 10 { mp + 3 } else { mp - 9 };
        let y = y + if m <= 2 { 1 } else { 0 };
        Self { y: y as i32, m: m as u32, d: d as u32 }
    }

    fn add_days(self, delta: i64) -> Self {
        Self::from_days(self.to_days() + delta)
    }

    // 0 = Monday .. 6 = Sunday (matches Python datetime.date.weekday())
    fn weekday(self) -> usize {
        ((self.to_days() + 3).rem_euclid(7)) as usize
    }
}

fn today_ymd() -> Ymd {
    let ts = now_secs() as i64;
    let mut tmv = tm::default();
    unsafe { localtime_r(&ts, &mut tmv) };
    Ymd {
        y: tmv.tm_year + 1900,
        m: (tmv.tm_mon + 1) as u32,
        d: tmv.tm_mday as u32,
    }
}

fn local_hour_and_next_boundary(ts: f64) -> (usize, f64) {
    let secs = ts as i64;
    let mut tmv = tm::default();
    unsafe { localtime_r(&secs, &mut tmv) };
    let hour = tmv.tm_hour.clamp(0, 23) as usize;
    let mut next = tmv;
    next.tm_min = 0;
    next.tm_sec = 0;
    next.tm_hour += 1;
    let b = unsafe { mktime(&mut next) } as f64;
    (hour, if b > ts { b } else { ts + 3600.0 })
}

struct DayData {
    spans: Vec<(f64, f64, String)>,
    unlocks: Vec<f64>,
    notes: Vec<String>,
}

fn read_day_file(dir: &Path, day: Ymd) -> DayData {
    let mut spans = Vec::new();
    let mut unlocks = Vec::new();
    let mut notes = Vec::new();
    let path = dir.join(format!("{}.tsv", day.fmt()));
    if let Ok(content) = fs::read_to_string(path) {
        for line in content.lines() {
            let fields: Vec<&str> = line.split('\t').collect();
            match fields.first().copied() {
                Some("s") if fields.len() == 4 => {
                    if let (Ok(s), Ok(e)) = (fields[1].parse::<f64>(), fields[2].parse::<f64>()) {
                        spans.push((s, e, fields[3].to_string()));
                    }
                }
                Some("u") if fields.len() >= 2 => {
                    if let Ok(t) = fields[1].parse::<f64>() {
                        unlocks.push(t);
                    }
                }
                Some("n") if fields.len() == 3 => {
                    notes.push(fields[2].to_string());
                }
                _ => {}
            }
        }
    }
    spans.sort_by(|a, b| a.0.partial_cmp(&b.0).unwrap_or(std::cmp::Ordering::Equal));
    DayData { spans, unlocks, notes }
}

fn first_recorded_day(dir: &Path) -> Option<Ymd> {
    let mut min_d: Option<Ymd> = None;
    if let Ok(rd) = fs::read_dir(dir) {
        for entry in rd.flatten() {
            let name = entry.file_name();
            let Some(s) = name.to_str() else { continue };
            let Some(stem) = s.strip_suffix(".tsv") else { continue };
            if let Some(d) = Ymd::parse(stem) {
                if min_d.map(|m| d < m).unwrap_or(true) {
                    min_d = Some(d);
                }
            }
        }
    }
    min_d
}

fn join_sessions(spans: &[(f64, f64, String)]) -> Vec<(f64, f64, String)> {
    let mut joined: Vec<(f64, f64, String)> = Vec::new();
    for (s, e, w) in spans {
        if let Some(last) = joined.last_mut() {
            if last.2 == *w && (*s - last.1) <= JOIN_SECS {
                if *e > last.1 {
                    last.1 = *e;
                }
                continue;
            }
        }
        joined.push((*s, *e, w.clone()));
    }
    joined
}

fn spans_by_hour(spans: &[(f64, f64, String)]) -> Vec<HashMap<String, f64>> {
    let mut hours = vec![HashMap::new(); 24];
    for (s0, e0, w) in spans {
        let mut s = *s0;
        let e = *e0;
        while e - s > 0.0 {
            let (hr, boundary) = local_hour_and_next_boundary(s);
            let stop = e.min(boundary);
            *hours[hr].entry(w.clone()).or_insert(0.0) += stop - s;
            s = stop;
        }
    }
    hours
}

fn period_bounds(view: &str, day: Ymd) -> (Ymd, Ymd) {
    match view {
        "week" => {
            let start = day.add_days(-(day.weekday() as i64));
            (start, start.add_days(6))
        }
        "month" => {
            let start = Ymd { y: day.y, m: day.m, d: 1 };
            let end = Ymd { y: day.y, m: day.m, d: days_in_month(day.y, day.m) };
            (start, end)
        }
        _ => (day, day),
    }
}

fn prev_period_bounds(view: &str, start: Ymd) -> (Ymd, Ymd) {
    if view == "month" {
        return period_bounds("month", start.add_days(-1));
    }
    let len = if view == "week" { 7 } else { 1 };
    let b = start.add_days(-len);
    (b, b.add_days(len - 1))
}

fn total_seconds_range(dir: &Path, start: Ymd, end: Ymd) -> f64 {
    let mut sum = 0.0;
    let mut d = start;
    while d <= end {
        let dd = read_day_file(dir, d);
        sum += dd.spans.iter().map(|(s, e, _)| (e - s).max(0.0)).sum::<f64>();
        d = d.add_days(1);
    }
    sum
}

fn avg_seconds_range(dir: &Path, start: Ymd, end: Ymd, since: Option<Ymd>, today: Ymd) -> f64 {
    let mut counted = 0i64;
    let mut d = start;
    while d <= end {
        if let Some(sn) = since {
            if d >= sn && d <= today {
                counted += 1;
            }
        }
        d = d.add_days(1);
    }
    if counted == 0 {
        0.0
    } else {
        total_seconds_range(dir, start, end) / counted as f64
    }
}

fn steam_name_lookup(window: &str) -> Option<String> {
    let id = window.strip_prefix("steam_app_")?;
    if id.is_empty() || !id.chars().all(|c| c.is_ascii_digit()) {
        return None;
    }
    let home = env::var("HOME").unwrap_or_else(|_| "/home/sadman".to_string());
    let libs = [
        format!("{}/.local/share/Steam/steamapps", home),
        format!("{}/.steam/steam/steamapps", home),
        format!("{}/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps", home),
    ];
    let fname = format!("appmanifest_{}.acf", id);
    for lib in &libs {
        let p = Path::new(lib).join(&fname);
        let Ok(txt) = fs::read_to_string(p) else { continue };
        for line in txt.lines() {
            let trimmed = line.trim();
            if let Some(rest) = trimmed.strip_prefix("\"name\"") {
                let val = rest.trim().trim_matches('"');
                if !val.is_empty() {
                    return Some(val.to_string());
                }
            }
        }
    }
    None
}

fn fmt_map_f64(m: &HashMap<String, f64>) -> String {
    let mut entries: Vec<(&String, &f64)> = m.iter().collect();
    entries.sort_by(|a, b| a.0.cmp(b.0));
    let parts: Vec<String> = entries
        .into_iter()
        .map(|(k, v)| format!("{}:{}", json_escape(k), v.round() as i64))
        .collect();
    format!("{{{}}}", parts.join(","))
}

fn fmt_map_i64(m: &BTreeMap<String, i64>) -> String {
    let parts: Vec<String> = m
        .iter()
        .map(|(k, v)| format!("{}:{}", json_escape(k), v))
        .collect();
    format!("{{{}}}", parts.join(","))
}

fn build_report_json(view: &str, day: Ymd, with_recent: bool) -> String {
    let dir = screentime_dir();
    let today = today_ymd();
    let since = first_recorded_day(&dir);
    let (start, end) = period_bounds(view, day);

    let mut days_json = Vec::new();
    let mut classes: HashMap<String, f64> = HashMap::new();
    let mut notifications: BTreeMap<String, i64> = BTreeMap::new();
    let mut heat = vec![vec![0.0f64; 24]; 7];
    let mut chart_week = Vec::new();
    let mut longest: Option<(f64, f64, String)> = None;
    let mut unlocks_total = 0usize;
    let mut total_all = 0i64;
    let mut counted = 0i64;

    let mut cur = start;
    while cur <= end {
        let dd = read_day_file(&dir, cur);
        let hrs = spans_by_hour(&dd.spans);
        let day_tot: f64 = dd.spans.iter().map(|(s, e, _)| (e - s).max(0.0)).sum();
        if let Some(sn) = since {
            if cur >= sn && cur <= today {
                counted += 1;
            }
        }
        unlocks_total += dd.unlocks.len();
        for app in &dd.notes {
            *notifications.entry(app.clone()).or_insert(0) += 1;
        }
        let mut per_class: HashMap<String, f64> = HashMap::new();
        for (s, e, w) in &dd.spans {
            let dur = (e - s).max(0.0);
            *per_class.entry(w.clone()).or_insert(0.0) += dur;
            *classes.entry(w.clone()).or_insert(0.0) += dur;
        }
        for (hr, tbl) in hrs.iter().enumerate() {
            let hr_sum: f64 = tbl.values().sum();
            heat[cur.weekday()][hr] += hr_sum;
        }
        for sess in join_sessions(&dd.spans) {
            let sdur = sess.1 - sess.0;
            if longest.as_ref().map(|l| sdur > (l.1 - l.0)).unwrap_or(true) {
                longest = Some(sess);
            }
        }
        let first_ts = dd.spans.first().map(|s| s.0.round() as i64).unwrap_or(0);
        let day_tot_r = day_tot.round() as i64;
        total_all += day_tot_r;
        days_json.push(format!(
            "{{\"date\":{},\"total\":{},\"unlocks\":{},\"notifications\":{},\"first\":{}}}",
            json_escape(&cur.fmt()),
            day_tot_r,
            dd.unlocks.len(),
            dd.notes.len(),
            first_ts
        ));
        chart_week.push(fmt_map_f64(&per_class));
        cur = cur.add_days(1);
    }

    let mut names_map: BTreeMap<String, String> = BTreeMap::new();
    for w in classes.keys() {
        if let Some(n) = steam_name_lookup(w) {
            names_map.insert(w.clone(), n);
        }
    }
    let names_json = format!(
        "{{{}}}",
        names_map
            .iter()
            .map(|(k, v)| format!("{}:{}", json_escape(k), json_escape(v)))
            .collect::<Vec<_>>()
            .join(",")
    );

    let longest_json = match longest {
        Some((s, e, w)) => format!(
            "{{\"seconds\":{},\"class\":{},\"start\":{}}}",
            (e - s).round() as i64,
            json_escape(&w),
            s.round() as i64
        ),
        None => "null".to_string(),
    };

    let (pb, pe) = prev_period_bounds(view, start);
    let prev_total = total_seconds_range(&dir, pb, pe).round() as i64;
    let prev_avg = avg_seconds_range(&dir, pb, pe, since, today).round() as i64;
    let average = if counted > 0 {
        (total_all as f64 / counted as f64).round() as i64
    } else {
        0
    };
    let since_str = since.map(|d| d.fmt()).unwrap_or_default();

    let mut extra = String::new();
    if view == "day" {
        let day_data = read_day_file(&dir, day);
        let hr_parts: Vec<String> = spans_by_hour(&day_data.spans)
            .iter()
            .map(fmt_map_f64)
            .collect();
        let sess_parts: Vec<String> = join_sessions(&day_data.spans)
            .into_iter()
            .map(|(s, e, w)| format!("[{},{},{}]", s.round() as i64, e.round() as i64, json_escape(&w)))
            .collect();
        let mut wk_cnt = 0i64;
        let mut wk_sum = 0.0;
        for off in -7..=-1 {
            let wd = day.add_days(off);
            if let Some(sn) = since {
                if wd >= sn {
                    wk_sum += total_seconds_range(&dir, wd, wd);
                    wk_cnt += 1;
                }
            }
        }
        let baseline = if wk_cnt > 0 {
            (wk_sum / wk_cnt as f64).round() as i64
        } else {
            0
        };
        extra.push_str(&format!(
            ",\"chart\":[{}],\"sessions\":[{}],\"baseline\":{}",
            hr_parts.join(","),
            sess_parts.join(","),
            baseline
        ));
    } else {
        let heat_rows: Vec<String> = heat
            .iter()
            .map(|row| {
                format!(
                    "[{}]",
                    row.iter().map(|v| (v.round() as i64).to_string()).collect::<Vec<_>>().join(",")
                )
            })
            .collect();
        extra.push_str(&format!(
            ",\"chart\":[{}],\"heat\":[{}]",
            chart_week.join(","),
            heat_rows.join(",")
        ));
    }

    if with_recent {
        let mut recent = Vec::new();
        for off in -6..=0 {
            let rd = today.add_days(off);
            let dd = read_day_file(&dir, rd);
            let mut pc: HashMap<String, f64> = HashMap::new();
            let mut rtot = 0.0;
            for (s, e, w) in &dd.spans {
                let dur = (e - s).max(0.0);
                *pc.entry(w.clone()).or_insert(0.0) += dur;
                rtot += dur;
            }
            recent.push(format!(
                "{{\"date\":{},\"total\":{},\"classes\":{}}}",
                json_escape(&rd.fmt()),
                rtot.round() as i64,
                fmt_map_f64(&pc)
            ));
        }
        extra.push_str(&format!(",\"recent\":[{}]", recent.join(",")));
    }

    format!(
        "{{\"view\":{},\"date\":{},\"from\":{},\"to\":{},\"today\":{},\"since\":{},\"total\":{},\"average\":{},\"classes\":{},\"notifications\":{},\"names\":{},\"unlocks\":{},\"days\":[{}],\"longest\":{},\"previous\":{},\"previousAverage\":{}{}}}",
        json_escape(view),
        json_escape(&day.fmt()),
        json_escape(&start.fmt()),
        json_escape(&end.fmt()),
        json_escape(&today.fmt()),
        json_escape(&since_str),
        total_all,
        average,
        fmt_map_f64(&classes),
        fmt_map_i64(&notifications),
        names_json,
        unlocks_total,
        days_json.join(","),
        longest_json,
        prev_total,
        prev_avg,
        extra
    )
}

pub fn run(args: &[String]) {
    let verb = args.first().map(|s| s.as_str()).unwrap_or("");
    match verb {
        "record" => record_loop(),
        "summary" => {
            println!("{}", build_report_json("day", today_ymd(), true));
        }
        "report" => {
            let view = args.get(1).map(|s| s.as_str()).unwrap_or("day");
            if !matches!(view, "day" | "week" | "month") {
                println!("{{\"error\":\"Invalid view\"}}");
                std::process::exit(1);
            }
            let day = match args.get(2) {
                Some(ds) => match Ymd::parse(ds) {
                    Some(d) => d,
                    None => {
                        println!("{{\"error\":{}}}", json_escape(&format!("Not a date: {}", ds)));
                        std::process::exit(1);
                    }
                },
                None => today_ymd(),
            };
            println!("{}", build_report_json(view, day, false));
        }
        _ => {
            eprintln!("Usage: screentime.py <record|summary|report <day|week|month> [YYYY-MM-DD]>");
            std::process::exit(2);
        }
    }
}
