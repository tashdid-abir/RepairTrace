"""Serve the approved interface on 8501; proxy JSON to FastAPI, never to Oracle."""

import json
import re
from html import escape
from pathlib import Path

import httpx
from fastapi import FastAPI, Request
from fastapi.responses import HTMLResponse, JSONResponse, Response
from fastapi.staticfiles import StaticFiles

from backend.core.config import FrontendSettings

ASSETS = Path(__file__).resolve().parent / "assets"
ROUTE = re.compile(
    r"(?:health(?:/db)?|staff|access|customers(?:/[1-9]\d*)?|devices|check-ins|jobs(?:/[1-9]\d*(?:/(?:estimate|inspections|parts|claims|events))?)?|parts(?:/history|/[1-9]\d*/price)?|claims/[1-9]\d*|events/[1-9]\d*|audit)\Z"
)

app = FastAPI(title="RepairTrace interface", docs_url=None, redoc_url=None, openapi_url=None)
app.mount("/assets", StaticFiles(directory=ASSETS), name="assets")


def settings():
    return FrontendSettings()


def transport():
    """Dependency seam for isolated HTTP tests."""
    return None


@app.get("/", response_class=HTMLResponse)
@app.get("/home", response_class=HTMLResponse)
def index():
    page = (ASSETS / "index.html").read_text(encoding="utf-8")
    return HTMLResponse(
        page.replace("__APP_NAME__", escape(settings().app_name)),
        headers={"Cache-Control": "no-store"},
    )


@app.api_route("/api/{path:path}", methods=["GET", "POST", "PATCH"])
async def proxy(path: str, request: Request):
    if not ROUTE.fullmatch(path):
        return JSONResponse({"error": {"message": "Unknown operation."}}, status_code=404)
    write = request.method != "GET"
    headers = {"Content-Type": "application/json"}
    if actor := request.headers.get("X-Staff-Id"):
        if not actor.isdecimal() or int(actor) < 1:
            return JSONResponse(
                {"error": {"message": "Choose an acting staff member."}}, status_code=422
            )
        headers["X-Staff-Id"] = actor
    try:
        body = await request.body() if write else None
        if body:
            json.loads(body)
        async with httpx.AsyncClient(
            base_url=settings().api_base_url.rstrip("/"),
            timeout=httpx.Timeout(25, connect=3),
            transport=transport(),
            follow_redirects=False,
        ) as client:
            result = await client.request(
                request.method,
                "/" + path,
                params=request.query_params,
                content=body,
                headers=headers,
            )
        data = result.json()
        return JSONResponse(
            data, status_code=result.status_code, headers={"Cache-Control": "no-store"}
        )
    except (json.JSONDecodeError, UnicodeDecodeError):
        return JSONResponse(
            {
                "error": {
                    "message": "The request or backend reply was not readable JSON. Refresh before retrying."
                }
            },
            status_code=502,
        )
    except (httpx.RequestError, httpx.InvalidURL):
        message = (
            "The reply was interrupted. Your change may have saved. Refresh and check the record before retrying."
            if write
            else "Cannot reach the backend. Start FastAPI and check the API address."
        )
        return JSONResponse({"error": {"message": message}}, status_code=503)
    except Exception:
        return JSONResponse(
            {
                "error": {
                    "message": "The interface could not complete the request. Refresh before retrying."
                }
            },
            status_code=500,
        )


@app.get("/favicon.ico", include_in_schema=False)
def favicon():
    return Response(status_code=204)


if __name__ == "__main__":
    import uvicorn

    uvicorn.run("frontend.app:app", host="127.0.0.1", port=8501)
