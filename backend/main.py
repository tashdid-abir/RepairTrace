"""ASGI entry point. Importing it never connects to Oracle."""

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse

from backend.api.routes import router
from backend.core.errors import AppError

app = FastAPI(
    title="RepairTrace", version="0.1.0", description="Repair operations and their provenance."
)
app.include_router(router)


@app.exception_handler(AppError)
async def app_error_handler(request: Request, error: AppError):
    return JSONResponse(status_code=error.status, content={"error": {"message": error.message}})


@app.exception_handler(RequestValidationError)
async def validation_handler(request: Request, error: RequestValidationError):
    # Do not echo request bodies, invalid values, or arbitrary exception contexts.
    details = [
        {"field": ".".join(map(str, item["loc"])), "message": item["msg"]}
        for item in error.errors()
    ]
    return JSONResponse(
        status_code=422,
        content={"error": {"message": "Check the form values.", "details": details}},
    )


@app.exception_handler(Exception)
async def unexpected_handler(request: Request, error: Exception):
    return JSONResponse(
        status_code=500,
        content={"error": {"message": "An unexpected error occurred. Refresh before retrying."}},
    )


if __name__ == "__main__":
    import uvicorn

    uvicorn.run("backend.main:app", host="127.0.0.1", port=8000)
