#!/bin/bash
import sqlite3
import json
import os

db = os.path.expanduser("~/.config/Code/User/globalStorage/state.vscdb")
ext_file = os.path.expanduser("~/.vscode/extensions/extensions.json")

conn = sqlite3.connect(db)
cur = conn.cursor()
cur.execute(
    "SELECT value FROM ItemTable WHERE key='extensionsIdentifiers/disabled'")
row = cur.fetchone()
conn.close()

disabled = set()
if row and row[0]:
    try:
        for e in json.loads(row[0]):
            disabled.add(e["id"].lower())
    except Exception:
        pass

with open(ext_file) as f:
    extensions = json.load(f)

enabled, disabled_list = [], []
for ext in extensions:
    ext_id = ext["identifier"]["id"].lower()
    (disabled_list if ext_id in disabled else enabled).append(ext_id)

for ext_id in sorted(enabled):
    print(f"ENABLED   {ext_id}")
print()
for ext_id in sorted(disabled_list):
    print(f"DISABLED  {ext_id}")
