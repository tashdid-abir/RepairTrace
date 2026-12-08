"""Reproduce the approved DOM/CSS and replace only its dummy data adapter."""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
source = (ROOT / "frontend/source/page_template.html").read_text(encoding="utf-8")
markup = source[: source.index("<style>")]
style = source.split("<style>", 1)[1].split("</style>", 1)[0]
script = source.split("<script>", 1)[1].rsplit("</script>", 1)[0]
# Remove host-only state, synthetic identities/records and simulated mutations.
script = re.sub(r"  const staff = \[[\s\S]*?\n  \];", "  let staff = [];", script, count=1)
for key in ("customers", "devices", "parts", "jobs", "events", "catalogHistory"):
    script = re.sub(
        r"^    " + key + r":\[.*\](,?)$", lambda m: f"    {key}:[]{m[1]}", script, flags=re.M
    )
a = script.index("  function restore(")
b = script.index("  const person", a)
script = script[:a] + script[b:]
a = script.index("  const emittedStates")
b = script.index("  function table(", a)
script = script[:a] + "  function persist() {}\n" + script[b:]
a = script.index("  root.addEventListener('submit',")
b = script.index("  function parseMoney(", a)
script = script[:a] + script[b:]
a = script.index("  render();\n  window.addEventListener('openai:set_globals'")
script = script[:a] + "  bootstrap();\n})();\n"
script = script.replace(
    "s.actor=({'Home':6,'New repair':1,'Manage repairs':3,'Parts catalog':3,'Customer records':6})[page]",
    "s.actor=actorFor(({'Home':'Manager','New repair':'Front Desk','Manage repairs':'Manager','Parts catalog':'Supervisor','Customer records':'Manager'})[page])",
)
script = script.replace(
    "s.actor=s.queue==='estimate'?3:2",
    "s.actor=actorFor(s.queue==='estimate'?'Supervisor':'Inspector')",
)
script = script.replace("staff.map(p=>`<option", "staff.filter(p=>p.selectable).map(p=>`<option")
# Read refreshes never persist business data in browser storage.
script = script.replace("render();persist();", "void refresh();")
script = script.replace(
    "if(b.dataset.useCustomer) {", "if(b.dataset.useCustomer) {s.deviceInitialized=false;"
)
script = script.replace(
    "if(b.dataset.deviceMode) {", "if(b.dataset.deviceMode) {s.deviceInitialized=true;"
)
script = script.replace(
    "function home() {",
    "function home() {if(person().role==='Front Desk')return '<div class=\"rtp-empty\">Use New repair to register a customer and device.</div>';",
)
script = re.sub(
    r"  function decisionReason\(job,claim\) \{[^\n]+",
    "  function decisionReason(job,claim) {return claim.justification||claim.reason||'';}",
    script,
)
script = script.replace(
    "job.intake>=dev(job).purchase&&job.intake<=dev(job).expiry?'Within period':'Outside period'",
    "displayDate(cl.purchaseUsed)+' – '+displayDate(cl.expiryUsed)",
)
script = script.replace(
    "displayDate(job.intake))}</dd></div><div><dt>Device purchase",
    "displayDate(claim?.intakeUsed||job.intake))}</dd></div><div><dt>Device purchase",
)
script = script.replace(
    "displayDate(dev(job).purchase))}</dd></div><div><dt>Warranty expiry",
    "displayDate(claim?.purchaseUsed||dev(job).purchase))}</dd></div><div><dt>Warranty expiry",
)
script = script.replace(
    'displayDate(dev(job).expiry))}</dd></div></dl></section><section class="rtp-source-card"',
    'displayDate(claim?.expiryUsed||dev(job).expiry))}</dd></div></dl></section><section class="rtp-source-card"',
)
# Staff attribution is returned from Oracle; old staff stay available for history.
script = script.replace(
    "staff.find(p=>p.id===h.actor).name", "staff.find(p=>p.id===h.actor)?.name||'Recorded staff'"
)
script = script.replace(
    "staff.find(p=>p.id===v.actor).name", "staff.find(p=>p.id===v.actor)?.name||'Recorded staff'"
)
script = script.replace(
    "staff.find(p=>p.id===cl.actor).name", "staff.find(p=>p.id===cl.actor)?.name||'Recorded staff'"
)
# Clear customer navigation when switching actor, and escape database staff labels.
script = script.replace(
    "s.selectedCustomer=101;s.recordTab='Why';",
    "s.selectedCustomer=null;s.recordsOpened=false;s.recordTab='Why';",
)
script = script.replace("${p.role} · ${p.name}</option>", "${e(p.role)} · ${e(p.name)}</option>")
script = script.replace(
    '<span class="rtp-proof-rule">Rule WARRANTY_V1</span>',
    "<span class=\"rtp-proof-rule\">Rule ${e(cl.raw?.rule_version||'WARRANTY_V1')}</span>",
)
live = (ROOT / "frontend/source/api_adapter.js").read_text(encoding="utf-8")
script = script.replace("  function parseMoney(", live + "\n  function parseMoney(")
# The product has the same shell. Only the mockup disclaimers are removed.
markup = re.sub(r'      <div class="rtp-side-footer">.*?</div>\n', "", markup)
markup = markup.replace("RepairTrace interactive design preview", "RepairTrace")
markup = re.sub(r'      <footer class="rtp-footer">.*?</footer>\n', "", markup)
markup = markup.replace(
    '<span class="rtp-mark" aria-hidden="true">R</span>',
    '<span class="rtp-mark" aria-hidden="true"><i data-lucide="wrench"></i></span>',
)
markup = markup.replace(
    '<main id="rtp-main"></main>', '<main id="rtp-main" aria-live="polite"></main>'
)
assets = ROOT / "frontend/assets"
(assets / "style.css").write_text(style, encoding="utf-8")
(assets / "app.js").write_text(script, encoding="utf-8")
(assets / "index.html").write_text(
    """<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>__APP_NAME__</title><link rel="icon" href="/assets/logo.svg">
<link rel="stylesheet" href="/assets/style.css"><style>html,body{margin:0;background:#18181b}body{padding:16px}button,select,summary{cursor:pointer}button:disabled{cursor:wait}#repairtrace-review{min-height:calc(100dvh - 32px)}.rtp-shell{min-height:calc(100dvh - 32px)}button,input,select,textarea{font-family:inherit}h1,h2,h3,p,dl{margin:0}button:focus-visible,select:focus-visible,summary:focus-visible{outline:3px solid #f5ac73;outline-offset:3px}</style>
<script defer src="/assets/lucide.min.js"></script><script defer src="/assets/app.js"></script></head><body>"""
    + markup
    + """</body></html>""",
    encoding="utf-8",
)
print("Built the approved interface with identical design CSS and live API operations.")
