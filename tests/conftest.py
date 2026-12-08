"""The default suite is isolated: accidental Oracle/network access is a failure."""

import httpx
import oracledb
import pytest


@pytest.fixture(autouse=True)
def no_live_connections(monkeypatch):
    def forbidden(*args, **kwargs):
        raise AssertionError("Live connections are disabled in the isolated test suite.")

    monkeypatch.setattr(oracledb, "connect", forbidden)
    monkeypatch.setattr(httpx.HTTPTransport, "handle_request", forbidden)
    monkeypatch.setattr(httpx.AsyncHTTPTransport, "handle_async_request", forbidden)
