#!/usr/bin/env python3
"""Builds the String Catalogs from the strings the compiler extracted (build/DerivedData/**/*.stringsdata).

Keeps every existing translation, adds new keys, marks keys that are no longer in the code as stale, and merges
translations from build/l10n/translations.json when present. Run after a Debug build:
    scripts/build.sh ios tv && scripts/sync_strings.py
"""
import glob, json, os, sys
from collections import defaultdict

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LANGS = ["el", "es-MX"]
INFO_PLIST = {
    "CFBundleDisplayName": "Glass Radio", "CFBundleName": "Glass Radio",
    "NSLocationWhenInUseUsageDescription": "Glass Radio uses your approximate location once, on this device, to find stations near you. It never leaves your device.",
    "NSCalendarsWriteOnlyAccessUsageDescription": "Glass Radio adds the shows you choose to your calendar. It cannot read your calendar.",
    "NSAlarmKitUsageDescription": "Glass Radio wakes you with an alarm and then plays the station you chose.",
}
CATALOGS = {
    "app/Localizable": "App/Resources/Localizable.xcstrings",
    "app/AppShortcuts": "App/Resources/AppShortcuts.xcstrings",
    "app/InfoPlist": "App/Resources/InfoPlist.xcstrings",
    "widgets/Localizable": "Widgets/Resources/Localizable.xcstrings",
    "tv/Localizable": "TV/Resources/Localizable.xcstrings",
}

def extracted():
    keys = defaultdict(set)
    for f in glob.glob(os.path.join(ROOT, "build/DerivedData/Build/Intermediates.noindex/**/Debug*/**/*.stringsdata"), recursive=True):
        d = json.load(open(f, encoding="utf-8"))
        target = "widgets" if "/GlassRadioWidgets.build/" in f else "tv" if "/GlassRadioTV.build/" in f else "app"
        for table, items in d.get("tables", {}).items():
            for it in items:
                keys[f"{target}/{table}"].add(it["key"])
    keys["app/InfoPlist"] = set(INFO_PLIST)
    return keys

def main():
    keys = extracted()
    if len(keys.get("app/Localizable", ())) < 50:
        sys.exit("Too few extracted strings: build the app (Debug) first.")
    tpath = os.path.join(ROOT, "build/l10n/translations.json")
    incoming = json.load(open(tpath, encoding="utf-8")) if os.path.exists(tpath) else {}
    # The Apple TV app shares many strings with the app: reuse the app's translations for them.
    app_cat = json.load(open(os.path.join(ROOT, CATALOGS["app/Localizable"]), encoding="utf-8"))["strings"]
    for k in keys.get("tv/Localizable", ()):
        for lang in LANGS:
            v = app_cat.get(k, {}).get("localizations", {}).get(lang, {}).get("stringUnit", {}).get("value")
            if v:
                incoming.setdefault("tv/Localizable", {}).setdefault(k, {}).setdefault(lang, v)
    for group, rel in CATALOGS.items():
        path = os.path.join(ROOT, rel)
        cat = json.load(open(path, encoding="utf-8")) if os.path.exists(path) else {"sourceLanguage": "en", "strings": {}, "version": "1.0"}
        strings = cat["strings"]
        wanted = keys.get(group, set())
        for k in sorted(wanted):
            entry = strings.setdefault(k, {})
            entry.pop("extractionState", None)
            locs = entry.setdefault("localizations", {})
            if group == "app/InfoPlist":
                locs["en"] = {"stringUnit": {"state": "translated", "value": INFO_PLIST[k]}}
            for lang in LANGS:
                have = locs.get(lang, {}).get("stringUnit", {}).get("value")
                new = incoming.get(group, {}).get(k, {}).get(lang)
                if new and not have:
                    locs[lang] = {"stringUnit": {"state": "translated", "value": new}}
            if group == "app/InfoPlist":
                entry["extractionState"] = "manual"
        for k in list(strings):
            if k not in wanted:
                strings[k]["extractionState"] = "stale"
        cat["strings"] = dict(sorted(strings.items()))
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as fh:
            json.dump(cat, fh, ensure_ascii=False, indent=2, sort_keys=False)
            fh.write("\n")
        missing = [k for k in wanted if any(not strings[k].get("localizations", {}).get(l) for l in LANGS)]
        print(f"{rel}: {len(wanted)} keys, {len(missing)} missing translations")
        for k in missing[:20]:
            print("   missing:", k)

if __name__ == "__main__":
    main()
