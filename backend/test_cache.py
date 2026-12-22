"""Offline contract tests for the RecognitionPipeline result cache.

The cache sits between a paid model call and the phone. Two promises matter:
a damaged cache entry must degrade to a miss (never to a 500 -- a truncated file
would otherwise fail that exact screenshot forever), and a failed cache write
must never discard a result the model was already paid for.

Runs fully offline: fake client, temporary directories. No Ark key, no network.
Same harness style as test_server.py / test_ark.py; console output is ASCII-only.
"""

import hashlib
import io
import json
import os
import shutil
import sys
import tempfile
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from pipeline import CACHE_VERSION, RecognitionPipeline
import pipeline


def expect(condition, message):
    return [] if condition else [message]


class FakeClient:
    def __init__(self, responses):
        self.queue = list(responses)
        self.calls = 0
        self.total_usage = {}

    def _charge(self):
        self.calls += 1
        self.total_usage["prompt_tokens"] = (
            self.total_usage.get("prompt_tokens", 0) + 800)
        self.total_usage["completion_tokens"] = (
            self.total_usage.get("completion_tokens", 0) + 120)

    def complete_text(self, system, user, image_data_url=None, max_tokens=32,
                      temperature=0.0):
        self._charge()
        return self.queue.pop(0)

    def complete_json(self, system, user, image_data_url=None, max_tokens=1200,
                      temperature=0.0):
        self._charge()
        return self.queue.pop(0)


TRAIN_OK = {"train_no": "G102", "depart_at": "2026-11-28T14:30:00"}


def cache_path(directory, image):
    digest = hashlib.sha256(image).hexdigest()
    return os.path.join(directory, CACHE_VERSION + "-" + digest + ".json")


def write_raw(directory, image, text):
    with io.open(cache_path(directory, image), "w", encoding="utf-8") as handle:
        handle.write(text)


def aged(directory, image, seconds):
    stamp = time.time() - seconds
    os.utime(cache_path(directory, image), (stamp, stamp))


class TempCache:
    def __enter__(self):
        self.dir = tempfile.mkdtemp(prefix="passcard-cache-test-")
        return self.dir

    def __exit__(self, *exc):
        shutil.rmtree(self.dir, ignore_errors=True)
        return False


def recognise(directory, image, responses=("train", dict(TRAIN_OK)), **kwargs):
    """Returns (result, client). A raised exception is a test failure, not a skip."""
    client = FakeClient(list(responses))
    pipe = RecognitionPipeline(client, cache_dir=directory, **kwargs)
    return pipe.recognize(image), client


CHECKS = []


def check(name):
    def wrap(fn):
        CHECKS.append((name, fn))
        return fn
    return wrap


@check("valid-entry-is-served-from-cache")
def check_hit():
    with TempCache() as d:
        image = b"cache-hit-image"
        first, client = recognise(d, image)
        calls_after_first = client.calls
        second, _ = recognise(d, image)
        problems = expect(first["cache_hit"] is False, "first call should miss")
        problems += expect(second["cache_hit"] is True, "second call should hit")
        problems += expect(second["model_calls"] == 0 and second["tokens"] == {},
                           "a cache hit reported usage: calls=%r tokens=%r"
                           % (second["model_calls"], second["tokens"]))
        problems += expect(second["fields"] == first["fields"],
                           "cached payload lost fields: %r vs %r"
                           % (second["fields"], first["fields"]))
        problems += expect(client.calls == calls_after_first,
                           "cache hit made extra model calls")
        return problems


@check("write-is-atomic-and-leaves-no-temp-file")
def check_atomic_write():
    with TempCache() as d:
        image = b"atomic-write-image"
        result, _ = recognise(d, image)
        problems = expect(result["ok"] is True, "recognition failed: %r" % result["errors"])
        leftovers = [n for n in os.listdir(d) if n.endswith(".tmp")]
        problems += expect(not leftovers, "temp files left behind: %r" % leftovers)
        problems += expect(os.path.exists(cache_path(d, image)),
                           "no cache file was written")
        with io.open(cache_path(d, image), encoding="utf-8") as handle:
            on_disk = json.load(handle)
        problems += expect(on_disk.get("fields") == result["fields"]
                           and on_disk.get("type") == "train",
                           "on-disk payload does not match the returned result: %r"
                           % on_disk)
        return problems


@check("truncated-entry-degrades-to-a-miss")
def check_truncated():
    with TempCache() as d:
        image = b"truncated-cache-image"
        write_raw(d, image, '{"type": "train", "fields": {"train_')
        result, client = recognise(d, image)
        problems = expect(result["cache_hit"] is False,
                          "a truncated cache file was served as a hit")
        problems += expect(client.calls == 2,
                           "expected a full re-recognition (2 calls), got %d"
                           % client.calls)
        problems += expect(result["ok"] is True and result["fields"] == TRAIN_OK,
                           "recovery did not produce a good card: %r" % result)
        return problems


@check("wrong-shaped-entry-degrades-to-a-miss")
def check_wrong_shape():
    with TempCache() as d:
        problems = []
        for label, payload in [("json-array", "[1, 2, 3]"),
                               ("json-string", '"train"'),
                               ("json-number", "42"),
                               ("empty-object", "{}"),
                               ("missing-type", '{"fields": {"train_no": "G1"}}'),
                               ("blank-type", '{"type": "", "fields": {}}')]:
            image = ("shape-%s" % label).encode("utf-8")
            write_raw(d, image, payload)
            try:
                result, client = recognise(d, image)
            except Exception as exc:
                problems.append("%s: recognize raised %s: %s"
                                % (label, type(exc).__name__, exc))
                continue
            problems += expect(result["cache_hit"] is False,
                               "%s was served as a cache hit" % label)
            problems += expect(client.calls == 2,
                               "%s: expected a full re-recognition, got %d calls"
                               % (label, client.calls))
            problems += expect(result["ok"] is True,
                               "%s: recovery failed with %r" % (label, result["errors"]))
        return problems


@check("unreadable-entry-degrades-to-a-miss")
def check_unreadable():
    with TempCache() as d:
        image = b"binary-garbage-image"
        with open(cache_path(d, image), "wb") as handle:
            handle.write(b"\xff\xfe\x00garbage-not-utf8")
        try:
            result, client = recognise(d, image)
        except Exception as exc:
            return ["recognize raised %s: %s" % (type(exc).__name__, exc)]
        problems = expect(result["cache_hit"] is False,
                          "an undecodable cache file was served as a hit")
        problems += expect(result["ok"] is True and client.calls == 2,
                           "recovery did not run a full recognition: calls=%d ok=%r"
                           % (client.calls, result["ok"]))
        return problems


@check("expired-entry-is-not-served")
def check_ttl_expiry():
    with TempCache() as d:
        image = b"ttl-image"
        recognise(d, image)
        aged(d, image, 100000)
        result, client = recognise(d, image)
        problems = expect(result["cache_hit"] is False,
                          "an entry older than cache_ttl was served")
        problems += expect(client.calls == 2,
                           "expected a fresh recognition, got %d calls" % client.calls)
        fresh = b"ttl-fresh-image"
        recognise(d, fresh)
        aged(d, fresh, 10)
        hit, _ = recognise(d, fresh)
        problems += expect(hit["cache_hit"] is True,
                           "an entry inside cache_ttl was not served")
        return problems


@check("clock-skew-towards-the-future-is-a-miss")
def check_future_mtime():
    with TempCache() as d:
        image = b"future-mtime-image"
        recognise(d, image)
        aged(d, image, -10 ** 9)
        result, client = recognise(d, image)
        problems = expect(result["cache_hit"] is False,
                          "an mtime in the future was treated as fresh")
        problems += expect(client.calls == 2,
                           "expected a fresh recognition, got %d calls" % client.calls)
        return problems


@check("a-broken-cache-dir-cannot-fail-a-recognition")
def check_unwritable_dir():
    with TempCache() as d:
        blocker = os.path.join(d, "not-a-directory")
        with io.open(blocker, "w", encoding="utf-8") as handle:
            handle.write("x")
        problems = []
        for label, kwargs in [("cache-dir-is-a-file", {"cache_dir": blocker}),
                              ("cache-dir-under-a-file",
                               {"cache_dir": os.path.join(blocker, "sub")})]:
            client = FakeClient(["train", dict(TRAIN_OK)])
            pipe = RecognitionPipeline(client, **kwargs)
            try:
                result = pipe.recognize(("unwritable-%s" % label).encode("utf-8"))
            except Exception as exc:
                problems.append("%s: recognize raised %s: %s"
                                % (label, type(exc).__name__, exc))
                continue
            problems += expect(result["ok"] is True and result["fields"] == TRAIN_OK,
                               "%s: a good result was lost: %r" % (label, result))
        return problems


@check("cache-disabled-means-no-disk-and-no-hit")
def check_no_cache_dir():
    client = FakeClient(["train", dict(TRAIN_OK)])
    pipe = RecognitionPipeline(client, cache_dir=None)
    image = b"no-cache-image"
    problems = []
    try:
        first = pipe.recognize(image)
        second = RecognitionPipeline(
            FakeClient(["train", dict(TRAIN_OK)]), cache_dir=None).recognize(image)
    except Exception as exc:
        return ["recognize raised %s: %s" % (type(exc).__name__, exc)]
    problems += expect(first["cache_hit"] is False and second["cache_hit"] is False,
                       "a cache_hit was reported with cache_dir=None")
    problems += expect(first["ok"] is True, "recognition failed: %r" % first["errors"])
    return problems


@check("a-poisoned-entry-does-not-spread")
def check_isolation():
    with TempCache() as d:
        poisoned = b"poisoned-image"
        healthy = b"healthy-image"
        write_raw(d, poisoned, "{not json at all")
        good, good_client = recognise(d, healthy)
        recovered, _ = recognise(d, poisoned)
        problems = expect(good["ok"] is True and good["cache_hit"] is False,
                          "a healthy image was affected by a poisoned neighbour: %r"
                          % good)
        problems += expect(recovered["ok"] is True and recovered["cache_hit"] is False,
                           "the poisoned image did not recover: %r" % recovered)
        again, again_client = recognise(d, healthy)
        problems += expect(again["cache_hit"] is True and again_client.calls == 0,
                           "the healthy image lost its own cache entry")
        return problems


@check("interrupted-write-keeps-the-previous-entry")
def check_interrupted_write():
    """The whole point of temp+replace: a write that dies halfway must leave the
    previous complete entry readable, not a truncated file that fails that
    screenshot forever."""
    class SabotagedJson:
        def __init__(self, real):
            self._real = real

        def load(self, *args, **kwargs):
            return self._real.load(*args, **kwargs)

        def dump(self, obj, handle, **kwargs):
            handle.write('{"type": "train", "fields": {"tr')
            raise ValueError("simulated interruption")

    with TempCache() as d:
        image = b"interrupted-write-image"
        recognise(d, image)
        path = cache_path(d, image)
        with io.open(path, encoding="utf-8") as handle:
            before = handle.read()
        aged(d, image, 100000)  # force a miss so a fresh write is attempted
        real_json = pipeline.json
        pipeline.json = SabotagedJson(real_json)
        try:
            result, _ = recognise(d, image)
        except Exception as exc:
            return ["recognize raised %s: %s" % (type(exc).__name__, exc)]
        finally:
            pipeline.json = real_json
        with io.open(path, encoding="utf-8") as handle:
            after = handle.read()
        problems = expect(after == before,
                          "an interrupted write damaged the cached entry: %r" % after[:60])
        problems += expect(result["ok"] is True and result["fields"] == TRAIN_OK,
                           "a failed cache write cost the result: %r" % result)
        problems += expect(not [n for n in os.listdir(d) if n.endswith(".tmp")],
                           "temp file left behind: %r" % os.listdir(d))
        aged(d, image, 0)  # the surviving entry is fresh again; is it readable?
        stale, stale_client = recognise(d, image)
        problems += expect(stale["cache_hit"] is True and stale_client.calls == 0,
                           "the surviving entry stopped being readable")
        problems += expect(stale["fields"] == TRAIN_OK,
                           "the surviving entry lost its payload: %r" % stale["fields"])
        return problems


def run():
    print("pipeline cache contract:")
    failed = 0
    for name, fn in CHECKS:
        try:
            problems = fn()
        except Exception as exc:
            problems = ["check blew up: %s: %s" % (type(exc).__name__, exc)]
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
