"""Settings' custom endpoint is isolated from the OpenAI voice and Live credentials."""

import asyncio
import json
import re
import sys
import time
from urllib.parse import urlsplit

import httpx

from ..config import Config, check_base_url
from . import _http
from .base import Message
from .openai_compatible import OpenAICompatibleProvider
from .openai_responses import OpenAIResponses

ACCOUNT = "OPENAI_COMPATIBLE_API_KEY"
VENDORS = ("custom-responses", "custom-chat")


def endpoint(value: str) -> str:
    value = value.strip().rstrip("/")
    check_base_url("custom", value)
    if any(c in value for c in "?#\\") or any(c.isspace() for c in value) or not urlsplit(value).hostname:
        raise ValueError("invalid custom base URL")
    return value


def configure(cfg, base):
    # Do not redirect other clients, particularly speech-to-text, to this endpoint.
    for vendor in VENDORS:
        cfg.base_urls[vendor] = endpoint(base)
        cfg.key_envs[vendor] = [ACCOUNT]


def create(model, config, vendor):
    base = endpoint(config.base_urls.get(vendor, ""))
    key = config.api_key(vendor)
    if not key:
        raise ValueError("自定义服务缺少 API 密钥")
    if vendor == "custom-chat":
        return OpenAICompatibleProvider(model, key, base, vendor=vendor)
    provider = OpenAIResponses(model, api_key=key, base_url=base)
    provider.name = f"{vendor}:{model}"
    return provider


def model_ids(body):
    rows = body.get("data", body.get("models", [])) if isinstance(body, dict) else body
    if not isinstance(rows, list):
        return []
    names = [item.get("id") if isinstance(item, dict) else item for item in rows]
    return sorted({s.strip() for s in names if isinstance(s, str) and 0 < len(s.strip()) <= 256 and s.isprintable()})


def failure(exc):
    # Never copy a server response, authorization header or URL into a status label.
    if isinstance(exc, (TimeoutError, httpx.TimeoutException)):
        return "连接超时"
    if isinstance(exc, httpx.HTTPStatusError):
        return f"HTTP {exc.response.status_code}"
    status = re.search(r"\bHTTP (\d{3})\b", str(exc))
    if status:
        return status[0]
    if isinstance(exc, httpx.RequestError):
        return "无法连接服务，请检查地址和网络"
    return "未收到有效响应，请检查协议和模型能力"


async def probe(data):
    from ..decide.base import Question
    from ..decide.structured import StructuredDecider

    cfg = Config()
    configure(cfg, data["url"])
    vendor = data["vendor"]
    if vendor not in VENDORS or not cfg.api_key(vendor):
        raise ValueError("invalid profile")
    if data["action"] == "list":
        key = cfg.api_key(vendor)
        base = cfg.base_urls[vendor]
        res = await _http.client(base).get(
            base + "/models", headers={"Authorization": f"Bearer {key}"}, timeout=15, follow_redirects=False
        )
        res.raise_for_status()
        names = [name for name in model_ids(res.json()) if key not in name]
        return {"models": names, "message": f"已获取 {len(names)} 个模型" if names else "未返回模型列表，可手动输入"}

    async def check(name, auxiliary):
        label = "辅助模型" if auxiliary else "主模型"
        started = time.monotonic()
        try:
            async with asyncio.timeout(45):
                provider = create(name, cfg, vendor)
                if auxiliary:
                    await StructuredDecider(provider).decide(
                        [Question("ready", "predicate", "Is the input text OK?")], text="OK"
                    )
                else:
                    messages = [Message("user", "Reply only OK")]
                    answer = "".join([part async for part in provider.stream(messages, max_tokens=128)])
                    if not answer.strip():
                        raise ValueError("empty")
            return True, f"{label}连接成功（{time.monotonic() - started:.1f} 秒）"
        except Exception as exc:
            return False, f"{label}失败 · {failure(exc)}"

    if data["action"] != "test" or not data["main"].strip() or not data["aux"].strip():
        raise ValueError("invalid selection")
    checks = await asyncio.gather(check(data["main"], False), check(data["aux"], True))
    return {"ok": all(ok for ok, _ in checks), "message": "\n".join(message for _, message in checks)}


async def checked_probe(data):
    async with asyncio.timeout(50):
        return await probe(data)


def command(_args):
    try:
        data = json.load(sys.stdin)
        result = asyncio.run(checked_probe(data))
    except Exception as exc:
        result = {"ok": False, "message": failure(exc)}
    print(json.dumps(result))
