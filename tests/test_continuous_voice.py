"""Continuous local audio through the real PCM/VAD and session handlers."""

import asyncio
import json
from unittest.mock import AsyncMock, Mock, call

import pytest

from freefall.config import Config
from freefall.server.session import HEADER, Session


def toggle(on):
    return json.dumps({"type": "input.audio.continuous", "data": {"on": on}})


def stream(s, *, speech=True):
    for i in range(32):
        pcm = b"\x00\x10" * 960 if speech and 3 <= i < 15 else bytes(1920)
        s.media(HEADER.pack(4, i * 0.04, i) + pcm)


@pytest.fixture
def voice(monkeypatch):
    s = Session(Config(stt="whisper:small", stt_language="zh", provider="fake:demo"))
    s.start = AsyncMock()
    s.emit = AsyncMock()
    stt = AsyncMock()
    monkeypatch.setattr("freefall.server.session.speech_problem", lambda _: None)
    monkeypatch.setattr("freefall.server.session.make_stt", lambda *_: stt)
    yield s, stt.transcribe
    asyncio.run(s.close())


def test_continuous_silence_noise_and_two_commands(voice):
    s, transcribe = voice

    async def run():
        await s.create({})
        assert s.emit.await_args_list[0].kwargs["continuous_voice"] == "whisper:small"
        await s.receive(toggle(True))
        s.emit.reset_mock()
        stream(s, speech=False)
        assert s.continuous_job is None
        transcribe.side_effect = ["[BLANK_AUDIO]", "打开备忘录", "看看屏幕"]
        for _ in range(3):
            stream(s)
            await s.continuous_job
        assert transcribe.await_count == 3
        assert s.start.await_args_list == [call("打开备忘录", user=True), call("看看屏幕", user=True)]
        s.emit.assert_not_awaited()
        await s.receive(toggle(False))
        stream(s)
        assert s.continuous is None and not s.audio

    asyncio.run(run())


@pytest.mark.parametrize("stop", ["toggle", "escape", "disconnect"])
def test_late_transcription_never_starts_after_stop(voice, stop):
    s, transcribe = voice

    async def late(*_):
        try:
            await asyncio.sleep(10)
        except asyncio.CancelledError:
            return "不应执行"

    async def run():
        transcribe.side_effect = late
        await s.receive(toggle(True))
        stream(s)
        await asyncio.sleep(0)
        transcribe.assert_awaited_once()
        stream(s)
        if stop == "toggle":
            await s.receive(toggle(False))
        elif stop == "escape":
            await s.receive(json.dumps({"type": "computer.input.nack", "data": {"scope": "escape"}}))
        else:
            await s.close()
        assert s.continuous is None and s.continuous_pending is None
        s.start.assert_not_awaited()

    asyncio.run(run())


def test_busy_task_only_accepts_spoken_stop(voice):
    s, transcribe = voice

    async def run():
        await s.receive(toggle(True))
        s.job = asyncio.create_task(asyncio.sleep(10))
        transcribe.side_effect = ["打开其他窗口", "停止。"]
        stream(s)
        await s.continuous_job
        assert not s.job.done()
        stream(s)
        await s.continuous_job
        assert s.job.cancelled() and s.continuous is None
        s.start.assert_not_awaited()
        s.emit.assert_any_await("continuous.state", on=False)

    asyncio.run(run())


def test_no_cloud_or_live_fallback(voice):
    s, transcribe = voice

    async def run():
        s.cfg.stt = "openai:whisper-1"
        await s.receive(toggle(True))
        s.emit.assert_awaited_once_with("continuous.state", on=False)
        stream(s)
        s.live = Mock()
        stream(s)
        s.live.feed_audio.assert_not_called()
        s.live = None
        assert s.continuous is None and not s.audio
        transcribe.assert_not_awaited()

    asyncio.run(run())
