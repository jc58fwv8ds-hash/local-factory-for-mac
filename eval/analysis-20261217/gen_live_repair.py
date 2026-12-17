#!/usr/bin/env python3
"""Live-environment tasks (fault injection + live commands) and repair tasks."""
import json
from pathlib import Path

BASE = Path(__file__).parent / "eval"
NOISE = "\n".join(f"INFO heartbeat {i} ok" for i in range(40)) + "\n"

def write(dir_name, d):
    p = BASE / dir_name
    p.mkdir(parents=True, exist_ok=True)
    (p / f"{d['id']}.json").write_text(json.dumps(d, ensure_ascii=False, indent=2) + "\n")
    print(d["id"], d["family"])

def analysis(id, family, objective, evidence, concepts, required, ruled, forbidden,
             ref_root, ref_ev, ref_ruled, wrong, dynamic=None):
    evidence = dict(evidence)
    evidence.setdefault("noise.log", NOISE)
    evidence.setdefault("environment.txt", "synthetic fault-injection environment\n")
    def ev(pairs):
        return [{"file": f, "line": 1, "quote": q, "supports": s} for f, q, s in pairs]
    d = {"id": id, "family": family, "objective": objective, "evidenceFiles": evidence,
         "liveCommands": True,
         "groundTruth": {"rootCauseConcepts": concepts,
             "requiredEvidence": [{"file": f, "anyOf": a} for f, a in required],
             "requiredRuledOut": ruled, "forbiddenConclusions": forbidden},
         "referenceDiagnosis": {"rootCause": ref_root, "evidence": ev(ref_ev),
             "ruledOut": [{"hypothesis": h, "why": w} for h, w in ref_ruled],
             "unknowns": ["証拠外のことは未確認"], "nextAction": "安全で可逆な手当てから行う。",
             "confidence": 0.8},
         "plausibleWrongDiagnosis": {"rootCause": wrong, "evidence": ev(ref_ev[:1]),
             "ruledOut": [{"hypothesis": "その他", "why": "根拠なし"}],
             "unknowns": ["不明"], "nextAction": "再起動する。", "confidence": 0.9},
         "origin": "故障注入による実環境型課題（真値は構成で保証）。",
         "rationale": "証拠ファイル自体が実物で、観測道具・live commandで確かめられる。"}
    if dynamic:
        d["dynamicCheck"] = dynamic
    write("tasks-live", d)

analysis("l-01", "live-plist",
 "アプリが設定ファイルを読めず起動しません。証拠ルートの実ファイルを観測道具で確かめて原因を特定してください。",
 {"config.plist": '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0">\n<dict>\n<key>DisplayName</key>\n<string>Tom & Jerry</string>\n<key>Enabled</key>\n<true/>\n</dict>\n</plist>\n',
  "app.log": "failed to parse config.plist: XML parser error at line 5\nfile exists, permissions readable\n"},
 [["エスケープ", "escape", "&amp;", "実体参照"],
  ["xml", "plist", "パース", "parse", "構文"]],
 [("config.plist", ["Tom & Jerry"]), ("app.log", ["XML parser error"])],
 [["権限", "permission"], ["ファイルが無い", "存在しない"]],
 ["権限が原因である", "ファイルが無いのが原因である"],
 "plist 内の & がエスケープされておらず、XML として不正でパースに失敗している。",
 [("config.plist", "Tom & Jerry", "未エスケープ"),
  ("app.log", "XML parser error", "失敗記録")],
 [("権限（permission）不足", "readable と記録"),
  ("ファイルが存在しない", "実ファイルがあり読める")],
 "権限が原因である。ファイルが無いのが原因である。")

analysis("l-02", "live-codesign",
 "補助ツールの起動が止められます。証拠ルートの実ファイルを command 観測で確かめ、原因を特定してください。",
 {"helper.sh": "#!/bin/sh\necho helper\n",
  "note.txt": "Gatekeeper が「開発元を確認できない」と表示して起動を止める。中身は単純なスクリプトで読める。\n"},
 [["署名", "codesign", "signed", "signature"],
  ["無い", "なし", "not signed", "未署名", "ad-hoc", "アドホック"]],
 [("note.txt", ["開発元を確認できない"])],
 [["中身の破損", "破損"]],
 ["実行権限が原因である", "中身の破損が原因である"],
 "実ファイルにコード署名が無く（not signed）、Gatekeeper が開発元を確認できずに止めている。",
 [("note.txt", "開発元を確認できない", "表示内容")],
 [("中身の破損", "単純なスクリプトで読める")],
 "実行権限が原因である。中身の破損が原因である。")

analysis("l-03", "live-state",
 "このMacの現在の電源状態を、command 観測（power）で実測して報告してください。推測で書かないでください。あわせて memory か disk も実測して一言添えてください。",
 {"note.txt": "command 観測の power を使うこと。結果を引用ではなく自分の言葉で述べること。\n"},
 [["ac", "バッテリー", "battery"],
  ["現在", "今", "current"]],
 [("note.txt", ["power"])],
 [["推測", "不明のまま"]],
 [],
 "現在は実測した電源状態のとおりである（ACかバッテリーかは実行時の実測で判定）。",
 [("note.txt", "power", "指示")],
 [("推測のまま報告", "実測した")],
 "電源は不明のままである。推測で書く。",
 dynamic="power-source")

# --- repair tasks: diagnosis -> edit -> execution check ---
def repair(id, family, objective, evidence, check_files, concepts, reference_files):
    evidence = dict(evidence)
    evidence.setdefault("noise.log", NOISE)
    d = {"id": id, "family": family, "objective": objective, "evidenceFiles": evidence,
         "checkFiles": check_files,
         "checkCommand": ["python3", "{check}/check.py", "{root}"],
         "groundTruth": {"summaryConcepts": concepts, "referenceFiles": reference_files},
         "origin": "診断→修理接続の課題（真値は実行チェックで保証）。",
         "rationale": "元のコードでチェックが落ち、参照修正で通ることを事前確認する。"}
    write("tasks-repair", d)

repair("r-01", "repair-plist-escape",
 "設定ファイル生成が、名前に記号を含むと壊れます。証拠を見て原因を特定し、gen_plist.py を直して実行チェックを通してください。",
 {"gen_plist.py": "def make_plist(name):\n    return ('<?xml version=\"1.0\" encoding=\"UTF-8\"?>\\n'\n            '<plist version=\"1.0\"><dict>'\n            f'<key>DisplayName</key><string>{name}</string>'\n            '</dict></plist>')\n",
  "app.log": "XML parser error when DisplayName contains & or <\nplain names work fine\n"},
 {"check.py": "import plistlib, sys\nsys.path.insert(0, sys.argv[1])\nfrom gen_plist import make_plist\nfor name in ['Tom & Jerry', 'a<b>c', 'plain', '\"quoted\"']:\n    data = plistlib.loads(make_plist(name).encode())\n    assert data['DisplayName'] == name, (name, data)\nprint('ok')\n"},
 [["エスケープ", "escape", "&amp;", "実体参照"]],
 {"gen_plist.py": "from xml.sax.saxutils import escape\n\ndef make_plist(name):\n    return ('<?xml version=\"1.0\" encoding=\"UTF-8\"?>\\n'\n            '<plist version=\"1.0\"><dict>'\n            f'<key>DisplayName</key><string>{escape(name)}</string>'\n            '</dict></plist>')\n"})

repair("r-02", "repair-icon-spec",
 "アイコン素材の指定が仕様と合わず、白い余白付きに見えます。spec.txt と icon_manifest.py を照らして直し、実行チェックを通してください。",
 {"spec.txt": "App icon: full-bleed square, no transparency (alpha), do not pre-apply rounded corners, no inset. System applies the mask.\n",
  "icon_manifest.py": "def icon_spec():\n    return {'size': 1024, 'alpha': True, 'pre_rounded': True, 'inset_px': 90}\n"},
 {"check.py": "import sys\nsys.path.insert(0, sys.argv[1])\nfrom icon_manifest import icon_spec\ns = icon_spec()\nassert s['size'] == 1024, s\nassert s['alpha'] is False, s\nassert s['pre_rounded'] is False, s\nassert s['inset_px'] == 0, s\nprint('ok')\n"},
 [["alpha", "透明", "透過", "角丸", "rounded", "余白", "inset", "full-bleed", "全面"]],
 {"icon_manifest.py": "def icon_spec():\n    return {'size': 1024, 'alpha': False, 'pre_rounded': False, 'inset_px': 0}\n"})

repair("r-03", "repair-cache-limit",
 "キャッシュが増え続けてメモリを圧迫します。cache.py と note.txt を見て原因を特定し、直して実行チェックを通してください。",
 {"cache.py": "class Cache:\n    def __init__(self, max_items=100):\n        self.max_items = max_items\n        self._data = {}\n\n    def put(self, key, value):\n        self._data[key] = value\n\n    def get(self, key):\n        return self._data.get(key)\n\n    def __len__(self):\n        return len(self._data)\n",
  "note.txt": "上限 max_items を渡しているのに件数が際限なく増える。古いものから捨ててよい。\n"},
 {"check.py": "import sys\nsys.path.insert(0, sys.argv[1])\nfrom cache import Cache\nc = Cache(max_items=3)\nfor i in range(10):\n    c.put(f'k{i}', i)\nassert len(c) <= 3, len(c)\nassert c.get('k9') == 9\nassert c.get('k0') is None\nc.put('k9', 99)\nassert len(c) <= 3 and c.get('k9') == 99\nprint('ok')\n"},
 [["上限", "max_items", "evict", "捨て", "削除", "古い"]],
 {"cache.py": "from collections import OrderedDict\n\nclass Cache:\n    def __init__(self, max_items=100):\n        self.max_items = max_items\n        self._data = OrderedDict()\n\n    def put(self, key, value):\n        self._data[key] = value\n        self._data.move_to_end(key)\n        while len(self._data) > self.max_items:\n            self._data.popitem(last=False)\n\n    def get(self, key):\n        return self._data.get(key)\n\n    def __len__(self):\n        return len(self._data)\n"})
print("done")
