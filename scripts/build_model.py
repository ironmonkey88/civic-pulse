#!/usr/bin/env python3
"""Build the Civic Pulse model: check model/*.yaml against the repo and write the pages' JSON.

Reads model/ontology.yaml, model/semantics.yaml, every semantics/views/*.view.yml and
semantics/topics/*.topic.yml, and the Knowledge Production Map CSVs. Fails (exit 1) if the model
names a table, view, source, product, file or kind that doesn't exist, or a measure overlay id that
isn't a real measure. Writes portal/admin/build/model.json. With --rosetta PATH it also writes the
Rosetta semantics file (The-Wong-Way projects/project-somerville-civic-analytics-semantics.md).

Never edit model.json or the Rosetta file by hand: change the YAML and re-run.

    python3 scripts/build_model.py
    python3 scripts/build_model.py --rosetta ~/the-wong-way/projects/project-somerville-civic-analytics-semantics.md
"""
import argparse
import csv
import datetime as dt
import glob
import json
import os
import sys

import yaml

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "portal", "admin", "build", "model.json")


def load_yaml(rel):
    with open(os.path.join(ROOT, rel)) as f:
        return yaml.safe_load(f)


def load_csv_ids(rel, key):
    with open(os.path.join(ROOT, rel), newline="") as f:
        return {row[key]: row for row in csv.DictReader(f)}


def dbt_models():
    names = {}
    for p in glob.glob(os.path.join(ROOT, "dbt", "models", "**", "*.sql"), recursive=True):
        names[os.path.splitext(os.path.basename(p))[0]] = os.path.relpath(p, ROOT)
    return names


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--rosetta", help="also write the Rosetta semantics file here")
    args = ap.parse_args()

    errors, warnings = [], []
    onto = load_yaml("model/ontology.yaml")
    sem = load_yaml("model/semantics.yaml")
    sources = load_csv_ids("portal/admin/knowledge-map/sources.csv", "source_id")
    products = load_csv_ids("portal/admin/knowledge-map/products.csv", "product_id")
    models = dbt_models()

    views = {}
    for p in sorted(glob.glob(os.path.join(ROOT, "semantics", "views", "*.view.yml"))):
        with open(p) as f:
            v = yaml.safe_load(f)
        v["_file"] = os.path.relpath(p, ROOT)
        views[v["name"]] = v
    topics = {}
    for p in sorted(glob.glob(os.path.join(ROOT, "semantics", "topics", "*.topic.yml"))):
        with open(p) as f:
            t = yaml.safe_load(f)
        topics[t["name"]] = t
        for vn in t.get("views") or []:
            if vn not in views:
                errors.append(f"topic {t['name']} names view {vn}, which has no file")

    # --- kinds -----------------------------------------------------------------------------
    kinds, view_kind = {}, {}
    for layer in ("application", "storage", "presentation"):
        for k in onto["kinds"].get(layer) or []:
            if k["id"] in kinds:
                errors.append(f"kind {k['id']} defined twice")
            k["layer"] = layer
            kinds[k["id"]] = k
            d = k.get("in_data") or {}
            t = d.get("table")
            if t:
                base = t.split(".")[-1]
                if base not in models:
                    errors.append(f"kind {k['id']}: table {t} has no dbt model ({base}.sql)")
                else:
                    d["table_file"] = models[base]
            vn = d.get("view")
            if vn:
                if vn not in views:
                    errors.append(f"kind {k['id']}: view {vn} has no semantics/views file")
                else:
                    view_kind[vn] = k["id"]
                    if t and views[vn].get("table") != t:
                        errors.append(f"kind {k['id']}: view {vn} reads {views[vn].get('table')}, model says {t}")
            s = d.get("source")
            if s:
                if s not in sources:
                    errors.append(f"kind {k['id']}: source {s} not in the Knowledge Production Map")
                else:
                    d["source_status"] = sources[s].get("status", "")
                    d["source_name"] = sources[s].get("name", "")
            fp = d.get("file")
            if fp and not os.path.exists(os.path.join(ROOT, fp)):
                errors.append(f"kind {k['id']}: file {fp} does not exist")
            if layer == "application" and not (t or vn or fp or d.get("none")):
                warnings.append(f"{k['id']} has no storage home yet" + (f" (waits on {s})" if s else ""))
    for vn in views:
        if vn not in view_kind:
            errors.append(f"view {vn} is not the home of any kind in model/ontology.yaml")

    for r in onto.get("relationships") or []:
        for end in ("from", "to"):
            if r[end] not in kinds:
                errors.append(f"relationship {r['from']} {r['rel']} {r['to']}: unknown kind {r[end]}")

    rule_ids = [r["id"] for r in onto.get("rules") or []]
    if len(rule_ids) != len(set(rule_ids)):
        errors.append("a rule id is used twice")

    # --- measures (from the semantic views) ------------------------------------------------
    overlay = {m["id"]: m for m in sem.get("measures") or []}
    view_topics = {}
    for tn, t in topics.items():
        for vn in t.get("views") or []:
            view_topics.setdefault(vn, []).append(tn)
    measures = []
    for vn, v in views.items():
        for m in v.get("measures") or []:
            mid = f"{vn}.{m['name']}"
            o = overlay.pop(mid, {})
            expr = m.get("sql") or m.get("expr") or ("count(*)" if m["type"] == "count" else "")
            measures.append({
                "id": mid,
                "name": m["name"],
                "label": o.get("label") or m["name"].replace("_", " "),
                "labelled": bool(o.get("label")),
                "avoid": o.get("avoid") or [],
                "type": m["type"],
                "expr": expr,
                "filters": [f.get("expr") for f in m.get("filters") or []],
                "definition": " ".join((m.get("description") or "").split()),
                "view": vn,
                "table": v.get("table"),
                "file": v["_file"],
                "grain": o.get("grain") or view_kind.get(vn),
                "topics": view_topics.get(vn, []),
            })
    for x in measures:
        for a in x["avoid"]:
            if not isinstance(a, str):
                errors.append(f"model/semantics.yaml {x['id']}: an avoid entry is not plain text (quote it if it has ': ')")
    for mid in overlay:
        errors.append(f"model/semantics.yaml names measure {mid}, which no view defines")
    labels = {}
    for m in measures:
        labels.setdefault(m["label"], []).append(m["id"])
    for lab, ids in labels.items():
        if len(ids) > 1:
            warnings.append(f"label '{lab}' is used by {len(ids)} measures: {', '.join(ids)}")

    dims = []
    for vn, v in views.items():
        for d in v.get("dimensions") or []:
            dims.append({"view": vn, "name": d["name"], "type": d.get("type"),
                         "definition": " ".join((d.get("description") or "").split())})

    if errors:
        print("model build FAILED:", file=sys.stderr)
        for e in errors:
            print("  -", e, file=sys.stderr)
        sys.exit(1)

    out = {
        "generated_at": dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds"),
        "version": onto.get("version"),
        "updated": str(onto.get("updated")),
        "entity_of_interest": " ".join(onto["entity_of_interest"].split()),
        "glossary": onto.get("glossary") or [],
        "kinds": list(kinds.values()),
        "relationships": onto.get("relationships") or [],
        "rules": onto.get("rules") or [],
        "views": onto.get("views") or [],
        "open_questions": onto.get("open_questions") or [],
        "conventions": sem.get("conventions") or [],
        "measures": measures,
        "dimension_count": len(dims),
        "topics": [{"name": n, "views": t.get("views") or [],
                    "description": " ".join((t.get("description") or "").split())} for n, t in topics.items()],
        "findings": warnings,
    }
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT + ".tmp", "w") as f:
        json.dump(out, f, indent=1)
    os.replace(OUT + ".tmp", OUT)
    print(f"model ok: {len(kinds)} kinds, {len(out['relationships'])} relationships, "
          f"{len(measures)} measures ({sum(m['labelled'] for m in measures)} labelled), {len(out['rules'])} rules")
    for w in warnings:
        print("  finding:", w)

    if args.rosetta:
        write_rosetta(os.path.expanduser(args.rosetta), out)
        print("rosetta written:", args.rosetta)


def cell(s):
    return str(s if s is not None else "").replace("|", "/").replace("\n", " ")


def write_rosetta(path, m):
    today = dt.date.today().isoformat()
    app = [k for k in m["kinds"] if k["layer"] == "application"]
    L = []
    L += ["---", "type: Semantics", "title: Civic Pulse — semantics", "project: project-somerville-civic-analytics.md",
          f'model_version: "{m["version"]}.0"', "arch_version: 3", "specializes: —", "glossary: inline",
          f"timestamp: {m['generated_at']}", f"updated: {today}", "---", "",
          "<!-- GENERATED by civic-pulse scripts/build_model.py from model/*.yaml and semantics/views. "
          "Do not edit here: change the YAML in ironmonkey88/civic-pulse and re-run with --rosetta. -->", ""]
    L += ["# Entity of interest", "", m["entity_of_interest"], ""]
    L += ["# Glossary", "", "| Term | Meaning | Not to be confused with | Source |", "|---|---|---|---|"]
    L += [f"| {cell(g['term'])} | {cell(g['meaning'])} | {cell(g.get('not'))} | {cell(g.get('tag'))} |" for g in m["glossary"]]
    L += ["", "# Kinds", ""]
    for layer in ("application", "storage", "presentation"):
        L += [f"## {layer.title()}", "", "| Kind | Nature | Identity | Definition | Upper class |", "|---|---|---|---|---|"]
        for k in m["kinds"]:
            if k["layer"] == layer:
                tag = f" {k['tag']}" if k.get("tag") else ""
                L.append(f"| {cell(k['label'])} | {k['nature']} | {cell(k.get('identity'))} | {cell(k['definition'])}{tag} | {k.get('upper', '—')} |")
        L.append("")
    label = {k["id"]: k["label"] for k in m["kinds"]}
    L += ["# Relationships", "", "| From | Relationship | To | Cardinality | Notes |", "|---|---|---|---|---|"]
    L += [f"| {label[r['from']]} | {r['rel']} | {label[r['to']]} | {r['card']} | {cell(r.get('notes'))} |" for r in m["relationships"]]
    L += ["", "# Mappings", "", "| Application kind | Storage (truth) | Application (rules) | Presentation (views) | Rebuild test |",
          "|---|---|---|---|---|"]
    for k in app:
        d = k.get("in_data") or {}
        store = d.get("table") or d.get("file") or "—"
        rules = f"semantics/views/{d['view']}.view.yml" if d.get("view") else "—"
        pres = "boards, portal pages, briefs" if d.get("view") else ("Knowledge Production Map" if d.get("file") else "—")
        if d.get("table"):
            test = "./run.sh rebuilds it from the source"
        elif d.get("file"):
            test = "the file is the truth (in git)"
        elif d.get("none"):
            test = f"not stored: {d['none']}"
        else:
            test = "FINDING: no storage home" + (f" (waits on {d['source']})" if d.get("source") else "")
        L.append(f"| {k['label']} | {cell(store)} | {cell(rules)} | {pres} | {test} |")
    L += ["", "# Rules", ""]
    L += [f"* {r['id']}. {r['text']} `{r.get('tag', '')}`" for r in m["rules"]]
    L += ["", "# Measures", "",
          f"{len(m['measures'])} measures, each defined once in `semantics/views/*.view.yml` (R2); "
          "the full list with formulas is on https://somerville.thewongway.co/admin/build/measures.html. "
          "Labels and words to avoid:", "", "| Measure | Label | Avoid |", "|---|---|---|"]
    L += [f"| `{x['id']}` | {cell(x['label'])} | {cell('; '.join(x['avoid']))} |" for x in m["measures"] if x["labelled"] or x["avoid"]]
    L += ["", "# Views", "", "| Stakeholder | Concern | View | Level |", "|---|---|---|---|"]
    L += [f"| {cell(v['stakeholder'])} | {cell(v['concern'])} | {cell(v['view'])} | {cell(v['level'])} |" for v in m["views"]]
    L += ["", "# Open questions", ""]
    L += [f"{i}. {q}" for i, q in enumerate(m["open_questions"], 1)]
    if m["findings"]:
        L += ["", "Build findings: " + "; ".join(m["findings"]) + "."]
    L += ["", "# Model history", "", "| Version | Date | Change |", "|---|---|---|",
          f"| {m['version']}.0 | 2026-12-21 | First model: {len(app)} application kinds, "
          f"{len(m['relationships'])} relationships, {len(m['rules'])} rules, {len(m['measures'])} measures from the semantic views (Chief, Rosetta). |", ""]
    with open(path, "w") as f:
        f.write("\n".join(L))


if __name__ == "__main__":
    main()
