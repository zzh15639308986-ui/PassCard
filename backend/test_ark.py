"""Offline contract tests for ark.py, the only path that spends real money.

Every recognition the phone asks for ends here: this module decides how many
times a failed model call is retried, which HTTP statuses count as transient,
how much of a vendor error body travels back to the phone's alert, and how
token usage is tallied for measure.py. None of that was covered before, so a
one-character change to the retry condition could quietly triple the bill or
turn a rate limit into a failed card.

Runs fully offline: a fake transport replays scripted responses and records
every request, a fake sleep records the backoff schedule instead of waiting.
No Ark key, no network. Console output is ASCII-only, same harness style as
test_server.py.
"""

import base64
import contextlib
import io
import json
import os
import sys
import tempfile
import time
import urllib.error
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from ark import (DEFAULT_ENDPOINT, ArkClient, ArkError, encode_image,
                 load_env_file)

ENDPOINT = "https://fake.ark.invalid/v3/chat/completions"
KEY = "ark-test-key"


def expect(condition, message):
    return [] if condition else [message]


class FakeResponse:
    def __init__(self, payload):
        self.body = json.dumps(payload).encode("utf-8")

    def read(self):
        return self.body

    def __enter__(self):
        return self

    def __exit__(self, *exc_info):
        return False


def ark_response(content, usage=None):
    return FakeResponse({"choices": [{"message": {"content": content}}],
                         "usage": usage if usage is not None else {"total_tokens": 10}})


def http_error(code, body=b""):
    return urllib.error.HTTPError(ENDPOINT, code, "boom", {}, io.BytesIO(body))


class FakeTransport:
    """Stands in for urllib.request.urlopen: replays scripted outcomes and
    records requests, so the retry policy is observable without a network.
    Calling it more often than scripted is itself a failure."""

    def __init__(self, outcomes):
        self.outcomes = list(outcomes)
        self.requests = []
        self.timeouts = []

    def __call__(self, request, timeout=None):
        self.requests.append(request)
        self.timeouts.append(timeout)
        if not self.outcomes:
            raise AssertionError("transport called more times than scripted")
        outcome = self.outcomes.pop(0)
        if isinstance(outcome, BaseException):
            raise outcome
        return outcome


class FakeSleep:
    def __init__(self):
        self.calls = []

    def __call__(self, seconds):
        self.calls.append(seconds)


def build(outcomes, **kwargs):
    transport = FakeTransport(outcomes)
    sleep = FakeSleep()
    kwargs.setdefault("api_key", KEY)
    kwargs.setdefault("model", "ep-test-model")
    kwargs.setdefault("endpoint", ENDPOINT)
    kwargs.setdefault("transport", transport)
    kwargs.setdefault("sleep", sleep)
    return ArkClient(**kwargs), transport, sleep


@contextlib.contextmanager
def env(**values):
    saved = {key: os.environ.get(key) for key in values}
    for key, value in values.items():
        if value is None:
            os.environ.pop(key, None)
        else:
            os.environ[key] = value
    try:
        yield
    finally:
        for key, value in saved.items():
            os.environ.pop(key, None)
            if value is not None:
                os.environ[key] = value


CHECKS = []


def check(name):
    def wrap(fn):
        CHECKS.append((name, fn))
        return fn
    return wrap


@check("request-shape-and-auth")
def check_request_shape():
    client, transport, _ = build([ark_response("train")])
    client.complete_text("sys-prompt", "user-prompt",
                         "data:image/jpeg;base64,AAAA", max_tokens=16,
                         temperature=0.0)
    problems = expect(len(transport.requests) == 1,
                      "expected exactly one request, got %d"
                      % len(transport.requests))
    if not transport.requests:
        return problems
    request = transport.requests[0]
    problems += expect(isinstance(request, urllib.request.Request),
                       "transport must get a Request, got %r" % type(request))
    problems += expect(request.full_url == ENDPOINT,
                       "expected the configured endpoint, got %r" % request.full_url)
    problems += expect(request.get_method() == "POST",
                       "expected POST, got %r" % request.get_method())
    problems += expect(request.get_header("Content-type") == "application/json",
                       "expected a JSON content type, got %r"
                       % request.get_header("Content-type"))
    problems += expect(request.get_header("Authorization") == "Bearer %s" % KEY,
                       "the key must ride in a Bearer header, got %r"
                       % request.get_header("Authorization"))
    problems += expect(transport.timeouts == [client.timeout],
                       "the client timeout must reach the socket, got %r"
                       % transport.timeouts)
    payload = json.loads(request.data.decode("utf-8"))
    problems += expect(payload["model"] == "ep-test-model",
                       "model missing from the payload: %r" % payload)
    problems += expect(payload["max_tokens"] == 16 and payload["temperature"] == 0.0,
                       "sampling budget not wired through: %r" % payload)
    problems += expect(payload["messages"][0] == {"role": "system",
                                                  "content": "sys-prompt"},
                       "system message malformed: %r" % payload["messages"][0])
    problems += expect(payload["messages"][1]["content"][0]
                       == {"type": "image_url",
                           "image_url": {"url": "data:image/jpeg;base64,AAAA"}},
                       "image part malformed: %r" % payload["messages"][1]["content"][0])
    problems += expect(payload["messages"][1]["content"][1]
                       == {"type": "text", "text": "user-prompt"},
                       "text part malformed: %r" % payload["messages"][1]["content"][1])
    # Reasoning tokens are billed as output; server.py turns them off on
    # purpose, so the payload must stay free of a "thinking" key by default.
    problems += expect("thinking" not in payload,
                       "thinking must be absent unless configured, got %r"
                       % payload.get("thinking"))
    return problems


@check("thinking-disabled-sent-when-configured")
def check_thinking_flag():
    client, transport, _ = build([ark_response("train")],
                                 thinking={"type": "disabled"})
    client.complete_text("sys", "user")
    payload = json.loads(transport.requests[0].data.decode("utf-8"))
    problems = expect(payload.get("thinking") == {"type": "disabled"},
                      "server.py pays for latency and output tokens if this "
                      "stops reaching the wire, got %r" % payload.get("thinking"))
    return problems


@check("endpoint-resolution")
def check_endpoint_resolution():
    with env(ARK_ENDPOINT=None):
        client, _, _ = build([], endpoint=None)
        problems = expect(client.endpoint == DEFAULT_ENDPOINT,
                          "expected the documented default endpoint, got %r"
                          % client.endpoint)
    with env(ARK_ENDPOINT=ENDPOINT):
        client, _, _ = build([], endpoint=None)
        problems += expect(client.endpoint == ENDPOINT,
                           "ARK_ENDPOINT must let the user point at a proxy, got %r"
                           % client.endpoint)
    return problems


@check("success-text-and-json")
def check_success():
    client, _, _ = build([ark_response("  train  ")])
    text = client.complete_text("sys", "user")
    problems = expect(text == "train",
                      "complete_text must strip the model's padding, got %r" % text)

    fenced = '```json\n{"type": "train", "fields": {"train_no": "G102"}}\n```'
    client, _, _ = build([ark_response(fenced)])
    got = client.complete_json("sys", "user")
    problems += expect(got == {"type": "train", "fields": {"train_no": "G102"}},
                       "complete_json must peel the fence, got %r" % got)
    return problems


@check("usage-accumulates-and-skips-junk")
def check_usage():
    client, _, _ = build([
        ark_response("a", {"prompt_tokens": 100, "completion_tokens": 20,
                           "total_tokens": 120}),
        ark_response("b", {"prompt_tokens": 7, "completion_tokens": 3,
                           "total_tokens": 10, "some_new_key": "n/a"}),
    ])
    client.complete_text("sys", "user")
    client.complete_text("sys", "user")
    # measure.py bills straight off this dict, so a partial tally is a wrong bill.
    problems = expect(client.total_usage == {"prompt_tokens": 107,
                                             "completion_tokens": 23,
                                             "total_tokens": 130},
                      "usage must sum across calls, got %r" % client.total_usage)
    problems += expect(client.calls == 2, "expected 2 calls, got %d" % client.calls)
    return problems


@check("malformed-response-is-ark-error")
def check_malformed():
    payloads = [{}, [], {"choices": []}, {"choices": [{"message": {}}]},
                {"choices": [{"message": {"content": None}}]}]
    problems = []
    for payload in payloads:
        client, _, _ = build([FakeResponse(payload)])
        try:
            client.complete_text("sys", "user")
            problems.append("payload %r did not raise" % payload)
        except ArkError as exc:
            problems += expect("malformed Ark response" in str(exc),
                               "payload %r gave %r" % (payload, str(exc)))
        except Exception as exc:
            problems.append("payload %r leaked %s: %s"
                            % (payload, type(exc).__name__, exc))
    return problems


@check("http-400-not-retried")
def check_400_no_retry():
    client, transport, sleep = build([http_error(400, b"invalid image")])
    try:
        client.complete_text("sys", "user")
        return ["a 400 must not be swallowed"]
    except ArkError as exc:
        message = str(exc)
    problems = expect(len(transport.requests) == 1,
                      "retrying a 400 burns money and latency, got %d attempts"
                      % len(transport.requests))
    problems += expect(sleep.calls == [], "a 400 must not wait, got %r" % sleep.calls)
    problems += expect(message.startswith("HTTP 400:"),
                       "expected the status in the message, got %r" % message)
    problems += expect("invalid image" in message,
                       "the vendor's reason must survive for diagnosis, got %r"
                       % message)
    return problems


@check("http-429-retried-on-backoff-schedule")
def check_429_retries():
    client, transport, sleep = build(
        [http_error(429, b"rate limited"), http_error(429, b"rate limited"),
         http_error(429, b"rate limited")])
    try:
        client.complete_text("sys", "user")
        return ["a 429 must end in an ArkError once retries run out"]
    except ArkError as exc:
        message = str(exc)
    problems = expect(len(transport.requests) == client.retries + 1,
                      "expected %d attempts, got %d"
                      % (client.retries + 1, len(transport.requests)))
    problems += expect(sleep.calls == [1, 1.5],
                       "backoff schedule must be backoff**attempt, got %r"
                       % sleep.calls)
    problems += expect("HTTP 429" in message and "rate limited" in message,
                       "expected the last status and body, got %r" % message)
    return problems


@check("http-503-recovers-on-retry")
def check_503_recovers():
    result = ark_response("train")
    client, transport, sleep = build([http_error(503, b"upstream busy"), result])
    text = client.complete_text("sys", "user")
    problems = expect(text == "train",
                      "a transient 5xx must still produce the card, got %r" % text)
    problems += expect(len(transport.requests) == 2,
                       "expected one retry then success, got %d attempts"
                       % len(transport.requests))
    problems += expect(sleep.calls == [1], "expected one backoff wait, got %r"
                       % sleep.calls)
    return problems


@check("error-detail-truncated-and-redacted")
def check_detail_bounds():
    body = b"x" * 200 + KEY.encode("utf-8") + b"y" * 5000
    client, _, _ = build([http_error(400, body)])
    try:
        client.complete_text("sys", "user")
        return ["a 400 must raise"]
    except ArkError as exc:
        message = str(exc)
    problems = expect(KEY not in message,
                      "a gateway echoing the Authorization header must not "
                      "carry the key on to logs and the phone's alert")
    problems += expect("[redacted]" in message,
                       "expected the key to be replaced, got %r" % message[:80])
    problems += expect(len(message) == len("HTTP 400: ") + 400,
                       "detail must be capped at 400 chars, got %d" % len(message))
    return problems


@check("network-error-retried")
def check_network_error():
    client, transport, sleep = build(
        [urllib.error.URLError("dns lookup failed")] * 3)
    try:
        client.complete_text("sys", "user")
        return ["a network error must end in an ArkError"]
    except ArkError as exc:
        message = str(exc)
    problems = expect(len(transport.requests) == 3,
                      "a Wi-Fi/DNS blip is transient and must be retried, got %d"
                      % len(transport.requests))
    problems += expect(sleep.calls == [1, 1.5],
                       "expected the backoff schedule, got %r" % sleep.calls)
    problems += expect(message.startswith("network:") and "dns lookup failed" in message,
                       "expected the transport reason, got %r" % message)
    return problems


@check("timeout-retried-as-network")
def check_timeout():
    client, _, _ = build([TimeoutError("timed out")] * 3)
    try:
        client.complete_text("sys", "user")
        return ["a timeout must end in an ArkError"]
    except ArkError as exc:
        message = str(exc)
    problems = expect(message.startswith("network:"),
                      "a slow model call is the common real failure and must be "
                      "retryable, got %r" % message)
    return problems


@check("default-retry-budget")
def check_retry_budget():
    client, _, _ = build([ark_response("train")])
    # Per model call the worst case is (retries + 1) * timeout plus the backoff
    # waits: 3 * 45 + 1 + 1.5 = 137.5s, and pipeline.py makes up to three calls.
    # The phone's RecognitionClient gives up at 90s, so these constants are a
    # deliberate budget, not trivia; changing them changes both the wait the
    # user stares at and the bill (see known_issues.md).
    problems = expect((client.timeout, client.retries, client.backoff) == (45, 2, 1.5),
                      "retry budget changed: timeout=%r retries=%r backoff=%r "
                      "(worst case per call was 137.5s against a 90s phone timeout)"
                      % (client.timeout, client.retries, client.backoff))
    # The seams must default to the real functions, or a production call would
    # silently stop retrying or stop waiting.
    with env(ARK_API_KEY=KEY, ARK_MODEL="ep-test-model", ARK_ENDPOINT=None):
        plain = ArkClient()
    problems += expect(plain.transport is urllib.request.urlopen,
                       "transport must default to urllib.request.urlopen, got %r"
                       % plain.transport)
    problems += expect(plain.sleep is time.sleep,
                       "sleep must default to time.sleep, got %r" % plain.sleep)
    return problems


@check("load-env-file-existing-env-wins")
def check_load_env_file():
    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "env-file.txt")
        with open(path, "w", encoding="utf-8-sig") as handle:
            handle.write("# a comment\n\n")
            handle.write("ARK_API_KEY=from-file\n")
            handle.write('QUOTED="double"\n')
            handle.write("SINGLE='single'\n")
            handle.write("NOEQUALS\n")
            handle.write("ARK_ENDPOINT=%s?a=b&c=d\n" % ENDPOINT)
        with env(ARK_API_KEY="from-shell", QUOTED=None, SINGLE=None,
                 ARK_ENDPOINT=None):
            loaded = load_env_file(path)
            problems = expect(os.environ.get("ARK_API_KEY") == "from-shell",
                              "a deliberate export must beat a stale key file, got %r"
                              % os.environ.get("ARK_API_KEY"))
            problems += expect(loaded == ["QUOTED", "SINGLE", "ARK_ENDPOINT"],
                               "expected only the keys it actually set, got %r" % loaded)
            problems += expect(not any("=" in name for name in loaded),
                               "load_env_file must return names, never values, got %r"
                               % loaded)
            problems += expect(os.environ.get("QUOTED") == "double"
                               and os.environ.get("SINGLE") == "single",
                               "quotes must be stripped, got %r / %r"
                               % (os.environ.get("QUOTED"), os.environ.get("SINGLE")))
            problems += expect(os.environ.get("ARK_ENDPOINT")
                               == "%s?a=b&c=d" % ENDPOINT,
                               "splitting on the first '=' must keep the rest, got %r"
                               % os.environ.get("ARK_ENDPOINT"))
            problems += expect("NOEQUALS" not in os.environ,
                               "a line without '=' must be skipped")
    return problems


@check("encode-image-data-url")
def check_encode_image():
    raw = b"\xff\xd8\xffabc"
    url = encode_image(raw)
    problems = expect(url == "data:image/jpeg;base64,%s"
                      % base64.b64encode(raw).decode(),
                      "data URL shape changed: %r" % url[:60])
    problems += expect(base64.b64decode(url.split(",", 1)[1]) == raw,
                       "the bytes the model sees must round-trip exactly")
    png = encode_image(b"\x89PNG", "image/png")
    problems += expect(png.startswith("data:image/png;base64,"),
                       "the mime must be honoured, got %r" % png[:40])
    return problems


def run():
    print("ark transport contract:")
    failed = 0
    for name, fn in CHECKS:
        problems = fn()
        if problems:
            failed += 1
            print("FAIL  %s" % name)
            for problem in problems:
                print("  - %s" % problem)
        else:
            print("ok    %s" % name)
    print("%d checks: %d passed, %d failed"
          % (len(CHECKS), len(CHECKS) - failed, failed))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(run())
