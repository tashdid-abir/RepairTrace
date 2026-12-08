"""Verify exact design reuse and the frontend HTTP boundary without servers."""

import re
import shutil
import subprocess
from pathlib import Path

import httpx
import pytest
from fastapi.testclient import TestClient

from backend.core.config import FrontendSettings
from frontend import app as frontend

ROOT = Path(__file__).resolve().parents[1]


def test_product_uses_the_exact_approved_design_css():
    source = (ROOT / "frontend/source/page_template.html").read_text(encoding="utf-8")
    approved_css = source.split("<style>", 1)[1].split("</style>", 1)[0]
    assert (ROOT / "frontend/assets/style.css").read_text(encoding="utf-8") == approved_css
    # All screen rendering remains the approved implementation, not native widgets.
    script = (ROOT / "frontend/assets/app.js").read_text(encoding="utf-8")
    for name in (
        "newRepair",
        "repairBanner",
        "decisionHistory",
        "inspectionWorkspace",
        "estimateWorkspace",
        "catalog",
        "catalogTable",
        "catalogHistory",
        "selectedRevision",
        "revisionCosts",
        "savedParts",
        "latestOutcome",
    ):
        pattern = (
            r"  function "
            + name
            + r"\([^\n]*\) \{[\s\S]*?(?=\n  function |\n  root\.addEventListener|\n  const )"
        )
        old = re.search(pattern, source)
        new = re.search(pattern, script)
        assert old is not None and new is not None, name
        if name not in {"selectedRevision", "catalogHistory"}:
            # Guard legacy attribution without altering any rendered elements/styles.
            normalized = old.group().replace(
                "staff.find(p=>p.id===cl.actor).name",
                "staff.find(p=>p.id===cl.actor)?.name||'Recorded staff'",
            )
            assert normalized == new.group(), name
    assert "window.openai" not in script
    assert "localStorage" not in script
    assert "Math.max" not in script
    assert "const approved=job.intake" not in script
    assert "Sadia Ahmed" not in script
    assert '"Amina Rahman"' not in script


def test_home_serves_the_same_shell_and_local_assets(monkeypatch):
    monkeypatch.setattr(frontend, "settings", lambda: FrontendSettings(_env_file=None))
    with TestClient(frontend.app) as client:
        response = client.get("/")
        assert response.status_code == 200
        assert 'id="repairtrace-review"' in response.text
        assert 'src="/assets/app.js"' in response.text
        assert "streamlit" not in response.text.lower()
        assert "Dummy data only" not in response.text
        assert client.get("/home").status_code == 200
        for path in ("style.css", "app.js", "lucide.min.js", "logo.svg"):
            assert client.get("/assets/" + path).status_code == 200
        assert "ORACLE_PASSWORD" not in response.text


def test_frontend_forwards_actual_json_actor_query_and_status(monkeypatch):
    seen = []

    def handler(request):
        seen.append(request)
        return httpx.Response(409, json={"error": {"message": "Repair is busy."}})

    monkeypatch.setattr(frontend, "transport", lambda: httpx.MockTransport(handler))
    monkeypatch.setattr(
        frontend,
        "settings",
        lambda: FrontendSettings(_env_file=None, api_base_url="http://backend"),
    )
    with TestClient(frontend.app) as client:
        response = client.post(
            "/api/jobs/1001/estimate?test=yes",
            headers={"X-Staff-Id": "6"},
            json={"labor_cost": "1700.25", "parts": [], "reason": "Estimate"},
        )
        assert response.status_code == 409
        assert response.json()["error"]["message"] == "Repair is busy."
    assert len(seen) == 1
    assert seen[0].headers["X-Staff-Id"] == "6"
    assert seen[0].url.path == "/jobs/1001/estimate"
    assert seen[0].url.params["test"] == "yes"
    assert b'"1700.25"' in seen[0].content


@pytest.mark.parametrize("method", ["GET", "POST"])
def test_proxy_timeout_is_readable_and_never_retried(monkeypatch, method):
    seen = []

    def timeout(request):
        seen.append(request)
        raise httpx.ReadTimeout("private backend URL and credentials", request=request)

    monkeypatch.setattr(frontend, "transport", lambda: httpx.MockTransport(timeout))
    with TestClient(frontend.app) as client:
        response = client.request(
            method,
            "/api/check-ins" if method == "POST" else "/api/staff",
            json={} if method == "POST" else None,
        )
    assert response.status_code == 503
    assert len(seen) == 1
    assert "private" not in response.text
    assert ("may have saved" in response.text) == (method == "POST")


def test_proxy_cannot_be_used_as_an_arbitrary_forwarder():
    with TestClient(frontend.app) as client:
        assert client.get("/api/http://other-host/secret").status_code == 404
        assert client.get("/api/staff", headers={"X-Staff-Id": "invalid"}).status_code == 422
        assert client.delete("/api/jobs/1001").status_code == 405


def test_browser_workflows_with_fake_dom_and_mock_http():
    node = shutil.which("node")
    if not node:
        pytest.skip("Node.js is needed only for the isolated JavaScript interaction test.")
    result = subprocess.run(
        [node, str(ROOT / "tests/test_browser_workflows.mjs")],
        cwd=ROOT,
        capture_output=True,
        text=True,
        timeout=45,
    )
    assert result.returncode == 0, result.stdout + result.stderr
