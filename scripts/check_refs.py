"""Vérifie qu'un HTML rendu sans embed-resources reste autonome et déplaçable :
chaque fichier local référencé (HTML + CSS locales) doit exister, avec un chemin relatif.
Usage : python3 scripts/check_refs.py chemin/vers/fichier.html   (code 1 si problème)"""
import os, re, sys, urllib.parse

html = sys.argv[1]
base = os.path.dirname(os.path.abspath(html))
seen, missing, absolute = set(), set(), set()

def check(ref, frm):
    ref = urllib.parse.unquote(ref.split("#")[0].split("?")[0])
    if not ref or re.match(r"^(data:|https?:|mailto:|//)", ref):
        return None
    if os.path.isabs(ref):
        absolute.add(ref)
        path = ref
    else:
        path = os.path.normpath(os.path.join(frm, ref))
    if path not in seen:
        seen.add(path)
        if not os.path.exists(path):
            missing.add(os.path.relpath(path, base))
    return path

text = open(html, encoding="utf8").read()
for ref in re.findall(r'(?:src|href|data-src|data-background-image)="([^"]+)"', text):
    p = check(ref, base)
    if p and p.endswith(".css") and os.path.exists(p):
        css = open(p, encoding="utf8", errors="ignore").read()
        for r in re.findall(r"url\(\s*[\"']?([^)\"']+)", css):
            check(r, os.path.dirname(p))

for m in sorted(missing):
    print(f"introuvable : {m}")
for a in sorted(absolute):
    print(f"chemin absolu : {a}")
sys.exit(1 if missing or absolute else 0)
