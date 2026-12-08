import pytest
from pydantic import ValidationError

from backend.core.config import Settings


@pytest.fixture(autouse=True)
def clean_environment(monkeypatch):
    for name in (
        "APP_NAME",
        "ORACLE_USER",
        "ORACLE_PASSWORD",
        "ORACLE_DSN",
        "API_HOST",
        "API_PORT",
        "API_BASE_URL",
    ):
        monkeypatch.delenv(name, raising=False)


def make_settings(**overrides):
    values = {
        "oracle_user": "repair_project",
        "oracle_password": "secret-pw",
        "oracle_dsn": "localhost:1521/XEPDB1",
    }
    values.update(overrides)
    return Settings(_env_file=None, **values)


def test_values_are_read_and_defaults_apply():
    settings = make_settings()
    assert settings.oracle_user == "repair_project"
    assert settings.oracle_dsn == "localhost:1521/XEPDB1"
    assert settings.api_port == 8000
    assert settings.api_base_url == "http://127.0.0.1:8000"


def test_environment_variables_are_used(monkeypatch):
    monkeypatch.setenv("ORACLE_USER", "someone")
    monkeypatch.setenv("ORACLE_PASSWORD", "pw")
    monkeypatch.setenv("ORACLE_DSN", "db:1521/X")
    monkeypatch.setenv("API_PORT", "9000")
    settings = Settings(_env_file=None)
    assert settings.oracle_user == "someone"
    assert settings.api_port == 9000


def test_password_is_hidden_when_printed():
    settings = make_settings()
    assert "secret-pw" not in repr(settings)
    assert "secret-pw" not in str(settings)
    assert settings.oracle_password.get_secret_value() == "secret-pw"


def test_blank_password_is_rejected():
    with pytest.raises(ValidationError):
        make_settings(oracle_password="")


def test_missing_required_values_are_rejected():
    with pytest.raises(ValidationError):
        Settings(_env_file=None)
