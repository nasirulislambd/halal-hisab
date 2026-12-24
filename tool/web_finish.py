#!/usr/bin/env python3
"""Finishes a web build (build/web) for hosting.

- removes files the app never loads (other CanvasKit variants, debug symbols, source
  maps, Flutter's deprecated service worker), which keeps the upload small;
- fills in sw.js (the offline copy) with this build's version and file list.

Run after `flutter build web`: python3 tool/web_finish.py build/web
"""
import hashlib
import json
import os
import sys

root = sys.argv[1] if len(sys.argv) > 1 else 'build/web'

REMOVE_DIRS = ['canvaskit/chromium', 'canvaskit/webparagraph']
REMOVE_FILES = [
    'flutter_service_worker.js',
    'canvaskit/skwasm.js', 'canvaskit/skwasm.wasm',
    'canvaskit/skwasm_heavy.js', 'canvaskit/skwasm_heavy.wasm',
    'canvaskit/wimp.js', 'canvaskit/wimp.wasm',
]

for d in REMOVE_DIRS:
    p = os.path.join(root, d)
    if os.path.isdir(p):
        for dirpath, _, files in os.walk(p, topdown=False):
            for f in files:
                os.remove(os.path.join(dirpath, f))
            os.rmdir(dirpath)
for f in REMOVE_FILES:
    p = os.path.join(root, f)
    if os.path.exists(p):
        os.remove(p)

files = []
for dirpath, _, names in os.walk(root):
    for n in names:
        rel = os.path.relpath(os.path.join(dirpath, n), root).replace(os.sep, '/')
        if n.endswith('.symbols') or n.endswith('.map'):
            os.remove(os.path.join(dirpath, n))
            continue
        files.append(rel)
files.sort()

# Never cached by the service worker itself, or only meaningful to the host.
skip = {'sw.js', '_headers', '_redirects', 'version.json', '.last_build_id', 'robots.txt',
        'about.html', 'privacy.html', 'sitemap.xml'}
cached = [f for f in files if f not in skip]

h = hashlib.sha256()
for f in cached:
    h.update(f.encode())
    with open(os.path.join(root, f), 'rb') as fh:
        h.update(hashlib.sha256(fh.read()).digest())
version = h.hexdigest()[:16]

# The start page is cached under "./" (that is what the app opens).
urls = ['./'] + [f for f in cached if f != 'index.html']

sw_path = os.path.join(root, 'sw.js')
with open(sw_path, encoding='utf-8') as fh:
    sw = fh.read()
if '__VERSION__' not in sw or '__FILES__' not in sw:
    sys.exit('sw.js has no __VERSION__ / __FILES__ placeholders (already finished?)')
sw = sw.replace("'__VERSION__'", json.dumps(version)).replace('__FILES__', json.dumps(urls, indent=2))
with open(sw_path, 'w', encoding='utf-8') as fh:
    fh.write(sw)

total = sum(os.path.getsize(os.path.join(root, f)) for f in cached)
print(f'web build {version}: {len(cached)} files, {total / 1024 / 1024:.1f} MB kept offline')
