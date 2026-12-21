"""Offline contract tests for the server.py HTTP layer.

The phone only ever talks to this server through /healthz and /recognize,
and RecognitionClientTests.swift on the iOS side asserts the mirror image
of every status code and body shape checked here. If the two ever drift,
the user sees a blank card or a bogus "backend unreachable" alert, so the
wire contract is pinned from both ends.

Runs fully offline: a real ThreadingHTTPServer on an ephemeral port, a
fake pipeline standing in for RecognitionPipeline. No Ark key, no network.
Console output is ASCII-only, same harness style as test_pipeline.py.
"""

import base64
import contextlib
import http.client
import json
import os
import socket
import sys
import threading

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import server
from ark import ArkError


def expect(condition, message):
    return [] if condition else [message]


class FakePipeline:
    """Stands in for RecognitionPipeline; also plays its own .client so
    /healthz can read model/endpoint without an ArkClient."""

    def __init__(self, result=None, exc=None):
        self.calls = []
        self.result = result
        self.exc = exc
        self.client = self
        self.model = "fake-model"
        self.endpoint = "https://fake.endpoint/v1"

    def recognize(self, image_bytes, mime="image/jpeg"):
        self.calls.append((image_bytes, mime))
        if self.exc is not None:
            raise self.exc
        return self.result


class QuietHandler(server.Handler):
    def log_message(self, fmt, *args):
        pass


@contextlib.contextmanager
def running(fake, token=""):
    saved = (server.PIPELINE, server.AUTH_TOKEN)
    server.PIPELINE, server.AUTH_TOKEN = fake, token
    httpd = server.ThreadingHTTPServer(("127.0.0.1", 0), QuietHandler)
    thread = threading.Thread(target=httpd.serve_forever, daemon=True)
    thread.start()
    try:
        yield httpd.server_address[1]
    finally:
        httpd.shutdown()
        httpd.server_close()
        thread.join(timeout=5)
        server.PIPELINE, server.AUTH_TOKEN = saved


def request(port, method, path, body=None, headers=None, conn=None):
    own = conn is None
    if own:
        conn = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
    conn.request(method, path, body=body, headers=headers or {})
    resp = conn.getresponse()
    data = resp.read()
    if own:
        conn.close()
    return resp.status, resp.getheader("Content-Type"), data


CHECKS = []


def check(name):
    def wrap(fn):
        CHECKS.append((name, fn))
        return fn
    return wrap


@check("healthz-200-model")
def check_healthz():
    fake = FakePipeline(result={"ok": True})
    with running(fake) as port:
        status, ctype, data = request(port, "GET", "/healthz")
    problems = expect(status == 200, "expected 200, got %s" % status)
    problems += expect(ctype and ctype.startswith("application/json"),
                       "expected a JSON content type, got %r" % ctype)
    body = json.loads(data) if data else {}
    problems += expect(body.get("ok") is True, "expected ok=True, got %r" % body)
    # iOS checkHealth() shows this model string in the connection test UI.
    problems += expect(body.get("model") == "fake-model",
                       "expected model=fake-model, got %r" % body.get("model"))
    return problems


@check("get-unknown-404")
def check_get_404():
    with running(FakePipeline()) as port:
        status, _, data = request(port, "GET", "/nope")
    problems = expect(status == 404, "expected 404, got %s" % status)
    body = json.loads(data) if data else {}
    problems += expect("error" in body, "expected an error field, got %r" % body)
    return problems


@check("recognize-raw-bytes-200")
def check_recognize_raw():
    result = {"ok": True, "type": "train", "fields": {"train_no": "G102"}}
    fake = FakePipeline(result=result)
    payload = b"\xff\xd8fake-jpeg-bytes"
    with running(fake) as port:
        status, _, data = request(port, "POST", "/recognize", body=payload,
                                  headers={"Content-Type": "image/jpeg"})
    problems = expect(status == 200, "expected 200, got %s" % status)
    problems += expect(json.loads(data) == result,
                       "iOS must receive the pipeline result verbatim, got %r" % data)
    problems += expect(fake.calls == [(payload, "image/jpeg")],
                       "pipeline must get the exact request bytes and mime, got %r"
                       % fake.calls)
    return problems


@check("recognize-ok-false-422")
def check_recognize_422():
    result = {"ok": False, "type": "train", "fields": {},
              "errors": ["missing depart_at"]}
    with running(FakePipeline(result=result)) as port:
        status, _, data = request(port, "POST", "/recognize", body=b"x",
                                  headers={"Content-Type": "image/jpeg"})
    # iOS treats 422 as a usable result (type recognised, fields incomplete)
    # and renders the card; anything else here strands the user with an alert.
    problems = expect(status == 422, "expected 422 for ok=False, got %s" % status)
    problems += expect(json.loads(data) == result,
                       "422 must still carry the result body, got %r" % data)
    return problems


@check("recognize-json-b64-decoded")
def check_recognize_json():
    fake = FakePipeline(result={"ok": True})
    raw = b"heic-bytes\x00\x01"
    body = json.dumps({"image_b64": base64.b64encode(raw).decode("ascii"),
                       "mime": "image/heic"}).encode("utf-8")
    with running(fake) as port:
        status, _, _ = request(port, "POST", "/recognize", body=body,
                               headers={"Content-Type": "application/json"})
    problems = expect(status == 200, "expected 200, got %s" % status)
    problems += expect(fake.calls == [(raw, "image/heic")],
                       "b64 payload must decode to the same bytes/mime, got %r"
                       % fake.calls)
    return problems


@check("recognize-json-b64-default-mime")
def check_recognize_json_default_mime():
    fake = FakePipeline(result={"ok": True})
    raw = b"jpeg-bytes"
    body = json.dumps({"image_b64": base64.b64encode(raw).decode("ascii")})
    with running(fake) as port:
        request(port, "POST", "/recognize", body=body.encode("utf-8"),
                headers={"Content-Type": "application/json"})
    return expect(fake.calls == [(raw, "image/jpeg")],
                  "mime must default to image/jpeg, got %r" % fake.calls)


@check("recognize-bad-json-400")
def check_bad_json():
    with running(FakePipeline()) as port:
        status, _, data = request(port, "POST", "/recognize", body=b"{not json",
                                  headers={"Content-Type": "application/json"})
    problems = expect(status == 400, "expected 400, got %s" % status)
    body = json.loads(data) if data else {}
    problems += expect("error" in body, "expected an error field, got %r" % body)
    return problems


@check("recognize-missing-image-key-400")
def check_missing_key():
    body = json.dumps({"mime": "image/jpeg"}).encode("utf-8")
    with running(FakePipeline()) as port:
        status, _, data = request(port, "POST", "/recognize", body=body,
                                  headers={"Content-Type": "application/json"})
    problems = expect(status == 400, "expected 400, got %s" % status)
    body = json.loads(data) if data else {}
    problems += expect("error" in body, "expected an error field, got %r" % body)
    return problems


@check("recognize-empty-image-400")
def check_empty_image():
    fake = FakePipeline(result={"ok": True})
    with running(fake) as port:
        status, _, data = request(port, "POST", "/recognize", body=b"",
                                  headers={"Content-Type": "image/jpeg"})
    problems = expect(status == 400, "expected 400, got %s" % status)
    body = json.loads(data) if data else {}
    problems += expect("empty image" in body.get("error", ""),
                       "expected an 'empty image' error, got %r" % body)
    problems += expect(fake.calls == [], "pipeline must not be called, got %r"
                       % fake.calls)
    return problems


@check("recognize-ark-error-502")
def check_ark_error():
    fake = FakePipeline(exc=ArkError("upstream quota exhausted"))
    with running(fake) as port:
        status, _, data = request(port, "POST", "/recognize", body=b"x",
                                  headers={"Content-Type": "image/jpeg"})
    problems = expect(status == 502, "expected 502, got %s" % status)
    body = json.loads(data) if data else {}
    # iOS maps 5xx to .http and shows this error string in the alert.
    problems += expect("upstream quota exhausted" in body.get("error", ""),
                       "expected the ArkError text in error, got %r" % body)
    return problems


@check("recognize-crash-500-then-recovers")
def check_internal_error():
    fake = FakePipeline(exc=RuntimeError("synthetic crash"))
    conn = None
    try:
        with running(fake) as port:
            status, _, data = request(port, "POST", "/recognize", body=b"x",
                                      headers={"Content-Type": "image/jpeg"})
            problems = expect(status == 500, "expected 500, got %s" % status)
            body = json.loads(data) if data else {}
            problems += expect(body.get("error", "").startswith("internal:"),
                               "expected an 'internal:' error, got %r" % body)
            # The promise of _fail(): every request gets an answer, and the
            # keep-alive connection survives the crash instead of dropping.
            fake.exc, fake.result = None, {"ok": True}
            conn = http.client.HTTPConnection("127.0.0.1", port, timeout=10)
            status2, _, data2 = request(port, "GET", "/healthz", conn=conn)
            status3, _, _ = request(port, "POST", "/recognize", body=b"y",
                                    headers={"Content-Type": "image/jpeg"},
                                    conn=conn)
            problems += expect(status2 == 200,
                               "server must keep answering after a 500, got %s"
                               % status2)
            problems += expect(status3 == 200,
                               "recovered recognize expected 200, got %s" % status3)
        return problems
    finally:
        if conn is not None:
            conn.close()


@check("auth-token-gates-both-routes")
def check_auth():
    fake = FakePipeline(result={"ok": True})
    with running(fake, token="sekrit") as port:
        s1, _, b1 = request(port, "GET", "/healthz")
        s2, _, _ = request(port, "POST", "/recognize", body=b"x",
                           headers={"Content-Type": "image/jpeg",
                                    "Authorization": "Bearer wrong"})
        s3, _, _ = request(port, "GET", "/healthz",
                           headers={"Authorization": "Bearer sekrit"})
        s4, _, _ = request(port, "POST", "/recognize", body=b"x",
                           headers={"Content-Type": "image/jpeg",
                                    "Authorization": "Bearer sekrit"})
    problems = expect(s1 == 401, "anonymous GET expected 401, got %s" % s1)
    problems += expect(json.loads(b1).get("error") == "missing or bad token",
                       "401 body mismatch: %r" % b1)
    problems += expect(s2 == 401, "wrong-token POST expected 401, got %s" % s2)
    problems += expect(s3 == 200, "correct-token GET expected 200, got %s" % s3)
    problems += expect(s4 == 200, "correct-token POST expected 200, got %s" % s4)
    problems += expect(fake.calls == [(b"x", "image/jpeg")],
                       "only the authorized POST may reach the pipeline, got %r"
                       % fake.calls)
    return problems


@check("recognize-bad-content-length-400")
def check_bad_content_length():
    fake = FakePipeline(result={"ok": True})
    with running(fake) as port:
        raw = socket.create_connection(("127.0.0.1", port), timeout=10)
        try:
            raw.sendall(b"POST /recognize HTTP/1.1\r\n"
                        b"Host: 127.0.0.1\r\n"
                        b"Content-Type: image/jpeg\r\n"
                        b"Content-Length: abc\r\n"
                        b"Connection: close\r\n\r\n")
            response = b""
            while True:
                chunk = raw.recv(4096)
                if not chunk:
                    break
                response += chunk
        finally:
            raw.close()
    problems = expect(b"400" in response.split(b"\r\n")[0],
                      "expected a 400 status line, got %r" % response[:80])
    problems += expect(b"bad Content-Length" in response,
                       "expected a 'bad Content-Length' body, got %r"
                       % response[-120:])
    problems += expect(fake.calls == [], "pipeline must not be called, got %r"
                       % fake.calls)
    return problems


def run():
    print("server http contract:")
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
