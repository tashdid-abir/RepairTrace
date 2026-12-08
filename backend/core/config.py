from functools import lru_cache
from pathlib import Path

from pydantic import SecretStr, field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

PROJECT_ROOT = Path(__file__).resolve().parents[2]


class FrontendSettings(BaseSettings):
    """The screen needs an API address, not database credentials."""

    model_config = SettingsConfigDict(
        env_file=PROJECT_ROOT / ".env", env_file_encoding="utf-8", extra="ignore"
    )
    app_name: str = "RepairTrace"
    api_base_url: str = "http://127.0.0.1:8000"


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=PROJECT_ROOT / ".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )

    app_name: str = "RepairTrace"
    oracle_user: str
    oracle_password: SecretStr
    oracle_dsn: str

    api_host: str = "127.0.0.1"
    api_port: int = 8000
    api_base_url: str = "http://127.0.0.1:8000"

    @field_validator("oracle_password")
    @classmethod
    def password_must_not_be_blank(cls, value: SecretStr) -> SecretStr:
        if not value.get_secret_value():
            raise ValueError("ORACLE_PASSWORD is blank. Type your password into .env.")
        return value


@lru_cache
def get_settings() -> Settings:
    return Settings()


class RuntimeSettings(BaseSettings):
    """Web requests use restricted accounts; owner credentials are ignored."""

    model_config = SettingsConfigDict(
        env_file=PROJECT_ROOT / ".env", env_file_encoding="utf-8", extra="ignore"
    )
    oracle_dsn: str
    rt_directory_password: SecretStr
    rt_front_desk_password: SecretStr
    rt_supervisor_password: SecretStr
    rt_inspector_password: SecretStr
    rt_manager_password: SecretStr

    @field_validator(
        "rt_directory_password",
        "rt_front_desk_password",
        "rt_supervisor_password",
        "rt_inspector_password",
        "rt_manager_password",
    )
    @classmethod
    def require_password(cls, value):
        if not value.get_secret_value().strip():
            raise ValueError("A restricted-account password is missing.")
        return value


@lru_cache
def get_runtime_settings() -> RuntimeSettings:
    return RuntimeSettings()
