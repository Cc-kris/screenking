"""Custom model settings stay isolated from the built-in OpenAI clients."""

import asyncio

import httpx
import pytest

from freefall.config import Config
from freefall.providers import _http, get_provider
from freefall.providers.custom import configure, endpoint, failure, model_ids


@pytest.mark.parametrize("vendor", ["custom-responses", "custom-chat"])
def test_serve_uses_saved_profile_for_both_models(monkeypatch, vendor):
    from freefall.cli import _config_from_args, build_parser, serve_notes

    monkeypatch.setenv("OPENAI_COMPATIBLE_API_KEY", "test-key")
    monkeypatch.setenv("FREEFALL_PROVIDER", f"{vendor}:old-model")
    args = build_parser().parse_args([
        "serve", "--app-provider", f"{vendor}:main", "--custom-base-url", "https://models.example/v1/",
        "--decider", f"structured:{vendor}:aux", "--stt", "whisper:turbo", "--stt-language", "zh",
    ])
    cfg = _config_from_args(args)
    serve_notes(cfg)
    assert cfg.provider == f"{vendor}:main"
    assert cfg.decider == f"structured:{vendor}:aux"
    assert cfg.api_key_source(vendor) == "OPENAI_COMPATIBLE_API_KEY"
    assert cfg.stt == "whisper:turbo" and cfg.stt_language == "zh"
    for spec in [cfg.provider, cfg.decider.removeprefix("structured:")]:
        assert get_provider(spec, cfg).base_url == "https://models.example/v1"


def test_custom_endpoint_is_validated_without_echoing_credentials():
    assert endpoint(" https://models.example/v1/ ") == "https://models.example/v1"
    for value in (
        "https://user:secret@models.example/v1",
        "https://models.example/v1?key=secret",
        "http://models.example/v1",
        "not a url",
    ):
        with pytest.raises(ValueError) as exc:
            endpoint(value)
        assert "secret" not in str(exc.value)


def test_custom_provider_configuration_does_not_redirect_openai_or_speech():
    cfg = Config()
    original_openai = cfg.base_urls.get("openai")
    original_whisper = cfg.base_urls.get("whisper")
    configure(cfg, "https://models.example/v1")
    assert cfg.base_urls["custom-responses"] == "https://models.example/v1"
    assert cfg.base_urls["custom-chat"] == "https://models.example/v1"
    assert cfg.base_urls.get("openai") == original_openai
    assert cfg.base_urls.get("whisper") == original_whisper


def test_provider_registry_routes_both_custom_protocols(monkeypatch):
    monkeypatch.setenv("OPENAI_COMPATIBLE_API_KEY", "secret")
    cfg = Config()
    configure(cfg, "https://models.example/v1")
    assert get_provider("custom-responses:model-a", cfg).name == "custom-responses:model-a"
    assert get_provider("custom-chat:model-b", cfg).name == "custom-chat:model-b"


def test_model_list_parser_accepts_openai_and_simple_shapes():
    assert model_ids({"data": [{"id": " b "}, {"id": "a"}, {"id": "a"}]}) == ["a", "b"]
    assert model_ids(["first", {"id": "second"}, {"id": "secret\nname"}, 4]) == ["first", "second"]
    assert model_ids({"unexpected": "shape"}) == []


def test_failure_never_includes_server_response_or_key():
    response = httpx.Response(401, text="secret-token rejected")
    exc = httpx.HTTPStatusError("secret-token rejected", request=httpx.Request("GET", "https://x"), response=response)
    assert failure(exc) == "HTTP 401"
    assert "secret-token" not in failure(ValueError("secret-token"))


def test_custom_check_lists_models_with_key_and_without_redirect(monkeypatch):
    monkeypatch.setenv("OPENAI_COMPATIBLE_API_KEY", "secret")
    seen = []

    def handle(request):
        seen.append(request)
        return httpx.Response(200, json={"data": [{"id": "model-x"}, {"id": "secret"}]})

    client = httpx.AsyncClient(transport=httpx.MockTransport(handle))
    monkeypatch.setattr(_http, "client", lambda base_url="": client)
    from freefall.providers.custom import probe

    result = asyncio.run(
        probe(
            {"url": "https://models.example/v1", "vendor": "custom-responses", "main": "", "aux": "", "action": "list"}
        )
    )
    assert result == {"models": ["model-x"], "message": "已获取 1 个模型"}
    assert seen[0].url == "https://models.example/v1/models"
    assert seen[0].headers["authorization"] == "Bearer secret"


def test_custom_check_exercises_main_and_auxiliary_models(monkeypatch):
    monkeypatch.setenv("OPENAI_COMPATIBLE_API_KEY", "secret")
    seen = []

    async def fake_stream(self, messages, **kwargs):
        seen.append((self.name, messages))
        yield "OK"

    class FakeStructuredDecider:
        def __init__(self, provider):
            self.provider = provider

        async def decide(self, questions, text):
            seen.append((self.provider.name, text))
            return object()

    from freefall.providers import custom

    monkeypatch.setattr(
        custom,
        "create",
        lambda model, config, vendor: type("P", (), {"name": f"{vendor}:{model}", "stream": fake_stream})(),
    )
    from freefall.decide import structured

    monkeypatch.setattr(structured, "StructuredDecider", FakeStructuredDecider)
    result = asyncio.run(
        custom.probe(
            {
                "url": "https://models.example/v1",
                "vendor": "custom-responses",
                "main": "planner",
                "aux": "judge",
                "action": "test",
            }
        )
    )
    assert result["ok"]
    assert "主模型连接成功" in result["message"]
    assert "辅助模型连接成功" in result["message"]
    assert {name for name, _ in seen} == {"custom-responses:planner", "custom-responses:judge"}
