"""Groq as a planner: OpenAI-compatible, its own key and address, 3 images a request."""

from freefall.config import DEFAULT_BASE_URLS, DEFAULT_KEY_ENVS, Config
from freefall.providers import get_provider


def test_groq_spec_reads_the_groq_key_and_address(monkeypatch):
    monkeypatch.setenv("GROQ_API_KEY", "gsk-test")
    p = get_provider("groq:qwen/qwen3.8-27b", Config())
    assert p.name == "groq:qwen/qwen3.8-27b"
    assert p.base_url == DEFAULT_BASE_URLS["groq"] == "https://api.groq.com/openai/v1"
    assert DEFAULT_KEY_ENVS["groq"] == ["GROQ_API_KEY"]
    assert p.headers()["authorization"] == "Bearer gsk-test"
    assert p.max_images == 3


def test_other_compatible_servers_have_no_image_cap():
    assert get_provider("ollama:qwen3-vl:4b-instruct", Config()).max_images == 0
