"""Pro verification tools synthesized from the 11 replica-skill workflows.

Implements standard-library WCAG contrast verification, weighted feature parity
scoring, codebase rebrand sweeping, App Store / Google Play listing linting, and
review feedback ranking directly over in-memory project artifacts.
"""

from __future__ import annotations

import csv
import io
import json
import os
import re
import unicodedata
from typing import Any, Dict, List, Optional, Tuple


# ---------------------------------------------------------------------------
# 1. Contrast Check (replica-design)
# ---------------------------------------------------------------------------

HEX_RE = re.compile(r"^#?([0-9a-fA-F]{3}|[0-9a-fA-F]{6})$")
CONTRAST_NEEDS = {"normal": (4.5, 7.0), "large": (3.0, 4.5), "ui": (3.0, 3.0)}


def _parse_hex(value: str) -> Tuple[int, int, int]:
    m = HEX_RE.match(value.strip())
    if not m:
        raise ValueError(f"not a hex colour: {value!r}")
    h = m.group(1)
    if len(h) == 3:
        h = "".join(c * 2 for c in h)
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16))


def _luminance(rgb: Tuple[int, int, int]) -> float:
    def chan(c: int) -> float:
        x = c / 255.0
        return x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4

    r, g, b = (chan(c) for c in rgb)
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast_ratio(fg: str, bg: str) -> float:
    la = _luminance(_parse_hex(fg))
    lb = _luminance(_parse_hex(bg))
    hi, lo = max(la, lb), min(la, lb)
    return (hi + 0.05) / (lo + 0.05)


def _flatten_colors(obj: Any, prefix: str = "") -> Dict[str, str]:
    out: Dict[str, str] = {}
    if isinstance(obj, dict):
        for key_name in ("value", "$value"):
            if key_name in obj and isinstance(obj[key_name], str) and HEX_RE.match(obj[key_name].strip()):
                out[prefix] = obj[key_name].strip()
                return out
        for k, v in obj.items():
            if k.startswith("$") or k.startswith("_"):
                continue
            key = f"{prefix}-{k}" if prefix else k
            out.update(_flatten_colors(v, key))
    elif isinstance(obj, str) and HEX_RE.match(obj.strip()):
        out[prefix] = obj.strip()
    return out


def contrast_audit(tokens: Dict[str, Any]) -> Dict[str, Any]:
    src = tokens.get("color", tokens.get("colors", tokens.get("colour", {})))
    cols = {k: v for k, v in _flatten_colors(src).items() if HEX_RE.match(v)}
    pairs = tokens.get("pairs")
    if not pairs:
        fg_keys = [k for k in cols if re.search(r"(^|-)(text|fg|on)(-|$)", k)]
        bg_keys = [k for k in cols if re.search(r"(^|-)(bg|background|surface)(-|$)", k)]
        pairs = [[f, b] for f in fg_keys for b in bg_keys]

    rows: List[Dict[str, Any]] = []
    for p in pairs:
        if len(p) < 2:
            continue
        fg, bg = p[0], p[1]
        size = p[2] if len(p) > 2 and p[2] in CONTRAST_NEEDS else "normal"
        if fg not in cols or bg not in cols:
            rows.append({"fg": fg, "bg": bg, "size": size, "aa": False, "error": "unknown token"})
            continue
        r = contrast_ratio(cols[fg], cols[bg])
        aa, aaa = CONTRAST_NEEDS[size]
        rows.append(
            {
                "fg": fg,
                "bg": bg,
                "size": size,
                "ratio": round(r, 2),
                "aa": r >= aa,
                "aaa": r >= aaa,
                "fg_hex": cols[fg],
                "bg_hex": cols[bg],
            }
        )

    failures = [r for r in rows if not r.get("aa", False)]
    return {
        "total_pairs": len(rows),
        "failing_aa": len(failures),
        "passed": len(rows) > 0 and len(failures) == 0,
        "rows": rows,
    }


# ---------------------------------------------------------------------------
# 2. Feature Parity Scoring (replica-diff)
# ---------------------------------------------------------------------------

PARITY_WEIGHT = {"must": 3, "should": 2, "could": 1, "p0": 3, "p1": 2, "p2": 1}
PARITY_CREDIT = {"yes": 1.0, "done": 1.0, "partial": 0.5, "no": 0.0, "": 0.0, "todo": 0.0}
PRIORITY_NAME = {3: "must", 2: "should", 1: "could"}


def parity_audit(features_csv: str) -> Dict[str, Any]:
    if not features_csv.strip():
        return {"feature_score": 0.0, "counted": 0, "must_have_done": 0, "must_have_total": 0, "shippable": False}

    reader = csv.DictReader(io.StringIO(features_csv.lstrip("\ufeff")))
    if not reader.fieldnames:
        return {"feature_score": 0.0, "counted": 0, "must_have_done": 0, "must_have_total": 0, "shippable": False}

    counted, skipped, extras = [], [], []
    for raw in reader:
        row = {(k or "").strip().lower(): (v or "").strip() for k, v in raw.items()}
        if not row.get("feature"):
            continue
        original = row.get("original", "yes").lower() or "yes"
        clone = row.get("clone", "").lower()
        prio = row.get("priority", "could").lower()
        if original in ("no", "n", "false"):
            extras.append(row)
            continue
        if clone == "skip":
            skipped.append(row)
            continue
        w = PARITY_WEIGHT.get(prio, 1)
        c = PARITY_CREDIT.get(clone, 0.0)
        counted.append(dict(row, weight=w, credit=c))

    total = sum(r["weight"] for r in counted)
    got = sum(r["weight"] * r["credit"] for r in counted)
    feature_score = round(100.0 * got / total, 1) if total else 0.0

    areas: Dict[str, List[Any]] = {}
    for r in counted:
        area = r.get("area") or "core"
        bucket = areas.setdefault(area, [0.0, 0.0, 0])
        bucket[0] += r["weight"] * r["credit"]
        bucket[1] += r["weight"]
        bucket[2] += 1

    by_area = sorted(
        (
            {"area": a, "score": round(100.0 * g / t, 1) if t else 0.0, "features": n}
            for a, (g, t, n) in areas.items()
        ),
        key=lambda d: d["score"],
    )

    missing = [r for r in counted if r["credit"] < 1.0]
    missing.sort(key=lambda r: (-r["weight"], r["credit"], r.get("area", ""), r["feature"]))
    musts = [r for r in counted if r["weight"] == 3]
    must_done = sum(1 for r in musts if r["credit"] == 1.0)

    def brief(r: Dict[str, Any]) -> Dict[str, str]:
        return {
            "feature": r["feature"],
            "area": r.get("area", ""),
            "priority": PRIORITY_NAME.get(r.get("weight", 1), "could"),
            "clone": r.get("clone", "") or "no",
            "notes": r.get("notes", ""),
        }

    return {
        "feature_score": feature_score,
        "overall": feature_score,
        "counted": len(counted),
        "must_have_done": must_done,
        "must_have_total": len(musts),
        "shippable": must_done == len(musts) and feature_score >= 80.0,
        "by_area": by_area,
        "missing": [brief(r) for r in missing],
        "skipped": [brief(r) for r in skipped],
        "extras": [brief(r) for r in extras],
    }


# ---------------------------------------------------------------------------
# 3. Rebrand Sweep (replica-brand)
# ---------------------------------------------------------------------------

SWEEP_HEX_RE = re.compile(r"#(?:[0-9a-fA-F]{6}|[0-9a-fA-F]{3})(?![0-9a-zA-Z])")


def _norm_hex(h: str) -> str:
    h = h.lower().lstrip("#")
    if len(h) == 3:
        h = "".join(c * 2 for c in h)
    return "#" + h


def brand_sweep(
    files: List[Dict[str, str]],
    avoid: Optional[List[str]] = None,
    domains: Optional[List[str]] = None,
    colors: Optional[List[str]] = None,
    include_replica: bool = False,
) -> Dict[str, Any]:
    avoid_list = [x.strip() for x in (avoid or []) if x and x.strip()]
    domain_list = [x.strip().lower() for x in (domains or []) if x and x.strip()]
    color_set = {_norm_hex(c) for c in (colors or []) if SWEEP_HEX_RE.fullmatch(c.strip())}

    patterns = []
    for name in avoid_list:
        parts = [re.escape(p) for p in re.split(r"[\s_-]+", name) if p]
        if parts:
            patterns.append(("name", name, re.compile(r"[\s_-]?".join(parts), re.I)))
    for d in domain_list:
        patterns.append(("domain", d, re.compile(re.escape(d), re.I)))

    hits: List[Dict[str, Any]] = []
    for item in files:
        path = (item.get("path") or "").lstrip("/")
        if not path:
            continue
        if not include_replica and (path.startswith("replica/") or path == "replica"):
            continue
        filename = os.path.basename(path)
        for kind, label, rx in patterns:
            if kind == "name" and rx.search(filename):
                hits.append({"file": path, "line": 0, "kind": "path", "match": label, "text": "file name"})

        content = item.get("content") or ""
        for idx, line in enumerate(content.splitlines(), 1):
            for kind, label, rx in patterns:
                if rx.search(line):
                    hits.append(
                        {
                            "file": path,
                            "line": idx,
                            "kind": kind,
                            "match": label,
                            "text": line.strip()[:160],
                        }
                    )
            if color_set:
                for m in SWEEP_HEX_RE.finditer(line):
                    nh = _norm_hex(m.group(0))
                    if nh in color_set:
                        hits.append(
                            {
                                "file": path,
                                "line": idx,
                                "kind": "color",
                                "match": nh,
                                "text": line.strip()[:160],
                            }
                        )

    return {
        "clean": len(hits) == 0,
        "hit_count": len(hits),
        "hits": hits[:50],
    }


# ---------------------------------------------------------------------------
# 4. Store Listing Linter (replica-launch)
# ---------------------------------------------------------------------------

STORE_LIMITS = {
    "app_store": {
        "name": 30,
        "subtitle": 30,
        "promotional_text": 170,
        "description": 4000,
        "keywords": 100,
        "whats_new": 4000,
    },
    "google_play": {
        "title": 30,
        "short_description": 80,
        "full_description": 4000,
    },
}
SHORT_FIELDS = {"name", "subtitle", "title", "short_description"}
CLAIMS_RE = re.compile(
    r"(#\s?1\b|\bnumber one\b|\bno\.? ?1\b|\bbest\b|\btop[- ]rated\b|\b(app|game) of the year\b"
    r"|\bfree\b|\bdiscount\b|\bsale\b|\b\d+% off\b|\bnew!?$)",
    re.I,
)
STOP_WORDS = {"a", "an", "and", "app", "for", "the", "to", "of", "with", "your", "you", "in", "on", "&"}


def _human_length(text: str) -> int:
    text = unicodedata.normalize("NFC", text or "")
    count = 0
    prev_joiner = False
    for ch in text:
        cat = unicodedata.category(ch)
        if ch == "\u200d":
            prev_joiner = True
            continue
        if cat in ("Mn", "Me") or ch in ("\ufe0f", "\ufe0e") or 0x1F3FB <= ord(ch) <= 0x1F3FF:
            continue
        if prev_joiner:
            prev_joiner = False
            continue
        count += 1
    return count


def listing_lint(listing: Dict[str, Any], avoid: Optional[List[str]] = None) -> Dict[str, Any]:
    issues: List[Dict[str, str]] = []
    avoid_list = [a.strip() for a in (avoid or listing.get("avoid") or []) if a and a.strip()]

    def add(level: str, store: str, field: str, message: str) -> None:
        issues.append({"level": level, "store": store, "field": field, "message": message})

    found_store = False
    for store, limits in STORE_LIMITS.items():
        data = listing.get(store)
        if not isinstance(data, dict) or not data:
            continue
        found_store = True
        for field, limit in limits.items():
            val = data.get(field, "") or ""
            n = _human_length(val)
            if not val:
                lvl = "error" if field in ("name", "title", "description", "full_description") else "warn"
                add(lvl, store, field, "empty")
                continue
            if n > limit:
                add("error", store, field, f"{n} characters, limit is {limit} ({n - limit} over)")
            for name in avoid_list:
                if re.search(rf"(?<!\w){re.escape(name)}(?!\w)", val, re.I):
                    add("error", store, field, f"mentions '{name}' in store metadata")
            if field in SHORT_FIELDS:
                m = CLAIMS_RE.search(val)
                if m:
                    add("warn", store, field, f"'{m.group(0).strip()}' reads as a ranking/price claim")
                if any(unicodedata.category(ch) == "So" or ord(ch) >= 0x1F000 for ch in val):
                    add("warn", store, field, "emoji in short field")
        if store == "app_store" and data.get("keywords"):
            kw_raw = data["keywords"]
            if re.search(r",\s", kw_raw):
                add("warn", store, "keywords", "spaces after commas waste characters")

    if not found_store:
        add("error", "-", "-", "no app_store or google_play section found")

    errors = sum(1 for i in issues if i["level"] == "error")
    warnings = sum(1 for i in issues if i["level"] == "warn")
    return {"passed": errors == 0, "errors": errors, "warnings": warnings, "issues": issues}


def run_project_audits(
    files: List[Dict[str, str]],
    avoid_names: Optional[List[str]] = None,
    avoid_domains: Optional[List[str]] = None,
    avoid_colors: Optional[List[str]] = None,
) -> Dict[str, Any]:
    """Run all deterministic replica audits over the current generated file tree."""
    file_map = {(f.get("path") or "").lstrip("/"): f.get("content", "") for f in files}
    report: Dict[str, Any] = {}

    # Contrast audit
    tokens_raw = file_map.get("replica/design/tokens.json")
    if tokens_raw:
        try:
            report["contrast"] = contrast_audit(json.loads(tokens_raw))
        except Exception as exc:
            report["contrast"] = {"passed": False, "error": str(exc)}

    # Parity audit
    features_csv = file_map.get("replica/features.csv")
    if features_csv:
        report["parity"] = parity_audit(features_csv)

    # Brand sweep audit
    brand_raw = file_map.get("replica/brand.json")
    avoid = list(avoid_names or [])
    domains = list(avoid_domains or [])
    colors = list(avoid_colors or [])
    if brand_raw:
        try:
            bjson = json.loads(brand_raw)
            avoid = bjson.get("avoid", avoid) or avoid
            domains = bjson.get("domains", domains) or domains
            colors = bjson.get("colors", colors) or colors
        except Exception:
            pass
    if avoid or domains or colors:
        report["sweep"] = brand_sweep(files, avoid=avoid, domains=domains, colors=colors)
    else:
        report["sweep"] = {"clean": True, "hit_count": 0, "hits": []}

    # Store listing lint
    listing_raw = file_map.get("replica/launch/listing.json")
    if listing_raw:
        try:
            report["listing"] = listing_lint(json.loads(listing_raw), avoid=avoid)
        except Exception as exc:
            report["listing"] = {"passed": False, "error": str(exc)}

    return report
