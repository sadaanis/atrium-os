#!/usr/bin/env python3
"""AnidOS Calendar .ics import, export, and web subscription helper."""

import argparse
import datetime
import json
import re
import sys
import urllib.request
import uuid


def unfold_ics(text):
    lines = text.replace("\r\n", "\n").replace("\r", "\n").split("\n")
    out = []
    for line in lines:
        if line.startswith((" ", "\t")) and out:
            out[-1] += line[1:]
        else:
            out.append(line)
    return out


def parse_dt(value):
    val = value.strip()
    if not val:
        return None, None, True
    val_clean = val.rstrip("Z")
    m_date = re.match(r"^(\d{4})(\d{2})(\d{2})$", val_clean)
    if m_date:
        d = f"{m_date.group(1)}-{m_date.group(2)}-{m_date.group(3)}"
        return d, "", True
    m_dt = re.match(r"^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})?", val_clean)
    if m_dt:
        d = f"{m_dt.group(1)}-{m_dt.group(2)}-{m_dt.group(3)}"
        t = f"{m_dt.group(4)}:{m_dt.group(5)}"
        return d, t, False
    return None, None, True


def parse_rrule(val):
    for part in val.split(";"):
        if part.startswith("FREQ="):
            freq = part.split("=", 1)[1].strip().lower()
            if freq in ("daily", "weekly", "monthly", "yearly"):
                return freq
    return "none"


def parse_ics_text(text, source="ics"):
    events = []
    cur = None
    for raw in unfold_ics(text):
        if raw == "BEGIN:VEVENT":
            cur = {}
        elif raw == "END:VEVENT" and cur is not None:
            start_d, start_t, all_day = parse_dt(cur.get("DTSTART", ""))
            if start_d:
                end_d, end_t, _ = parse_dt(cur.get("DTEND", ""))
                events.append({
                    "id": cur.get("UID") or f"ics-{uuid.uuid4().hex[:10]}",
                    "title": cur.get("SUMMARY", "(No Title)").replace("\\,", ",").replace("\\n", " "),
                    "date": start_d,
                    "endDate": end_d or start_d,
                    "startTime": start_t or ("09:00" if not all_day else ""),
                    "endTime": end_t or ("10:00" if not all_day else ""),
                    "allDay": all_day,
                    "location": cur.get("LOCATION", "").replace("\\,", ","),
                    "notes": cur.get("DESCRIPTION", "").replace("\\n", "\n").replace("\\,", ","),
                    "category": "Subscribed" if source != "ics" else "Imported",
                    "colorToken": "blue" if source != "ics" else "accent",
                    "repeat": parse_rrule(cur.get("RRULE", "")),
                    "reminderMinutes": 15,
                    "source": source,
                })
            cur = None
        elif cur is not None and ":" in raw:
            k_full, v = raw.split(":", 1)
            k = k_full.split(";", 1)[0].upper()
            cur[k] = v
    return events


def export_ics(events_json_path, out_ics_path):
    with open(events_json_path, encoding="utf-8") as f:
        data = json.load(f)
    events = data.get("events", []) if isinstance(data, dict) else data
    lines = [
        "BEGIN:VCALENDAR",
        "VERSION:2.0",
        "PRODID:-//AnidOS//Calendar//EN",
    ]
    for ev in events:
        if ev.get("source", "local") != "local":
            continue
        date_compact = (ev.get("date") or "").replace("-", "")
        if not date_compact:
            continue
        lines.append("BEGIN:VEVENT")
        lines.append(f"UID:{ev.get('id', uuid.uuid4().hex)}@anidos")
        lines.append(f"SUMMARY:{(ev.get('title') or '').replace(',', '\\,')}")
        if ev.get("allDay", True):
            lines.append(f"DTSTART;VALUE=DATE:{date_compact}")
        else:
            st = (ev.get("startTime") or "09:00").replace(":", "") + "00"
            et = (ev.get("endTime") or "10:00").replace(":", "") + "00"
            lines.append(f"DTSTART:{date_compact}T{st}")
            lines.append(f"DTEND:{date_compact}T{et}")
        if ev.get("location"):
            lines.append(f"LOCATION:{ev['location'].replace(',', '\\,')}")
        if ev.get("notes"):
            lines.append(f"DESCRIPTION:{ev['notes'].replace(chr(10), '\\n').replace(',', '\\,')}")
        rep = ev.get("repeat", "none")
        if rep in ("daily", "weekly", "monthly", "yearly"):
            lines.append(f"RRULE:FREQ={rep.upper()}")
        lines.append("END:VEVENT")
    lines.append("END:VCALENDAR")
    with open(out_ics_path, "w", encoding="utf-8") as f:
        f.write("\r\n".join(lines) + "\r\n")
    print(json.dumps({"ok": True, "exported": len(events), "path": out_ics_path}))


def main():
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_imp = sub.add_parser("import")
    p_imp.add_argument("path")

    p_sub = sub.add_parser("fetch-url")
    p_sub.add_argument("url")

    p_exp = sub.add_parser("export")
    p_exp.add_argument("json_path")
    p_exp.add_argument("out_path")

    args = parser.parse_args()
    if args.cmd == "import":
        with open(args.path, encoding="utf-8", errors="replace") as f:
            evs = parse_ics_text(f.read(), source="ics")
        print(json.dumps({"ok": True, "events": evs}))
    elif args.cmd == "fetch-url":
        req = urllib.request.Request(args.url, headers={"User-Agent": "AnidOS-Calendar/1.0"})
        with urllib.request.urlopen(req, timeout=12) as resp:
            raw = resp.read().decode("utf-8", errors="replace")
        evs = parse_ics_text(raw, source=args.url)
        print(json.dumps({"ok": True, "events": evs}))
    elif args.cmd == "export":
        export_ics(args.json_path, args.out_path)


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print(json.dumps({"ok": False, "error": str(exc)}))
        sys.exit(1)
