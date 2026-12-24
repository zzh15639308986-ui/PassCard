"""Offline contract tests for the pipeline's paid repair round.

A repair round is the only place where the pipeline spends money to improve a
result it already has, so its acceptance rule decides two things at once: what
the phone shows, and whether the next look at that screenshot is free (an
accepted result is cached). Judging the raw repair payload while serving it
wholesale let one paid round delete fields the first extraction had read
correctly -- a train card without a train number, a subscription without a
price -- and then cache the truncated card as a hit.

The invariant every check here serves: the object that is validated is the
object that is served, and a repair may only add or correct, never remove.

Runs fully offline: fake client, no Ark key, no network. Same harness style as
test_cache.py / test_passes.py; console output is ASCII-only.
"""

import os
import shutil
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from ark import ArkError, strip_to_json
from passes import PASS_TYPES, SPEC, validate
from pipeline import (MISSING_PREFIX, RecognitionPipeline, merge_reread,
                      split_errors)


def expect(condition, message):
    return [] if condition else [message]


class FakeClient:
    """Stands in for ArkClient. Queued Exception instances are raised, strings
    go through strip_to_json exactly like the real complete_json."""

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

    def _next(self):
        if not self.queue:
            raise AssertionError("FakeClient ran out of queued responses")
        item = self.queue.pop(0)
        if isinstance(item, Exception):
            raise item
        return item

    def complete_text(self, system, user, image_data_url=None, max_tokens=32,
                      temperature=0.0):
        self._charge()
        return self._next()

    def complete_json(self, system, user, image_data_url=None, max_tokens=1200,
                      temperature=0.0):
        self._charge()
        value = self._next()
        return strip_to_json(value) if isinstance(value, str) else value


class TempCache:
    def __enter__(self):
        self.dir = tempfile.mkdtemp(prefix="passcard-repair-test-")
        return self.dir

    def __exit__(self, *exc):
        shutil.rmtree(self.dir, ignore_errors=True)
        return False


def recognise(responses, image=b"repair-probe-image", repair=True,
              cache_dir=None):
    """Returns (result, client). A raised exception is a failure, not a skip."""
    client = FakeClient(list(responses))
    pipe = RecognitionPipeline(client, cache_dir=cache_dir, repair=repair)
    return pipe.recognize(image), client


def structural(pass_type, fields):
    return [e for e in validate(pass_type, fields)
            if not e.startswith(MISSING_PREFIX)]


# The first extraction read the train correctly but garbled the datetime --
# the exact shape that earns a repair round.
TRAIN_FIRST = {"train_no": "G102", "depart_at": "11月28日下午两点半",
               "from_station": "上海虹桥", "seat": "07车09F号"}
TRAIN_DATE_ONLY = {"depart_at": "2026-11-28T14:00:00"}

CHECKS = []


def check(name):
    def wrap(fn):
        CHECKS.append((name, fn))
        return fn
    return wrap


@check("repair-cannot-drop-fields-the-first-extraction-read")
def check_keeps_dropped_fields():
    result, client = recognise(["train", dict(TRAIN_FIRST), dict(TRAIN_DATE_ONLY)])
    problems = expect(result["model_calls"] == 3,
                      "expected a repair round, got %d calls" % result["model_calls"])
    problems += expect(result["fields"].get("train_no") == "G102",
                       "the repair round cost the card its train_no: %r" % result["fields"])
    problems += expect(result["fields"].get("from_station") == "上海虹桥",
                       "the repair round cost the card its from_station: %r" % result["fields"])
    problems += expect(result["fields"].get("seat") == "07车09F号",
                       "the repair round cost the card its seat: %r" % result["fields"])
    problems += expect(result["fields"].get("depart_at") == "2026-11-28T14:00:00",
                       "the repaired datetime was not taken: %r" % result["fields"].get("depart_at"))
    problems += expect(result["ok"] is True,
                       "expected ok=True, got errors=%r" % result["errors"])
    return problems


@check("repair-cannot-blank-a-required-field")
def check_keeps_blanked_field():
    result, _ = recognise(["train", dict(TRAIN_FIRST),
                           {"train_no": "", "depart_at": "2026-11-28T14:00:00"}])
    problems = expect(result["fields"].get("train_no") == "G102",
                       "a blank train_no from the repair overwrote a good one: %r"
                       % result["fields"])
    problems += expect(
        not any("accepted without 'train_no'" in w for w in result["warnings"]),
        "the response claims train_no is missing while serving it: %r" % result["warnings"])
    return problems


@check("restored-fields-are-named-in-the-warnings")
def check_reports_restored_fields():
    result, _ = recognise(["train", dict(TRAIN_FIRST), dict(TRAIN_DATE_ONLY)])
    joined = " ".join(result["warnings"])
    problems = expect("repair omitted" in joined,
                      "silently restoring fields hides a misbehaving model: %r"
                      % result["warnings"])
    for key in ("train_no", "from_station", "seat"):
        problems += expect(key in joined,
                           "warning does not name the restored field %s: %r" % (key, joined))
    return problems


@check("repair-cannot-drop-a-correct-number-field")
def check_keeps_number_field():
    result, _ = recognise([
        "subscription",
        {"service": "腾讯视频", "cycle": "biweekly", "price": "\uffe525.00"},
        {"service": "腾讯视频", "cycle": "monthly"}])
    problems = expect(result["fields"].get("price") == 25.0,
                      "the repair round cost the card its price: %r" % result["fields"].get("price"))
    problems += expect(result["fields"].get("cycle") == "monthly",
                       "the value the repair was asked to fix was not taken: %r"
                       % result["fields"].get("cycle"))
    problems += expect(result["ok"] is True, "expected ok=True, got %r" % result["errors"])
    return problems


@check("repair-may-add-fields-the-first-pass-missed")
def check_allows_additions():
    result, _ = recognise([
        "train",
        {"train_no": "G102", "depart_at": "两点半"},
        {"depart_at": "2026-11-28T14:00:00", "seat": "07车09F号"}])
    problems = expect(result["fields"].get("seat") == "07车09F号",
                      "a field the repair added was thrown away: %r" % result["fields"])
    problems += expect(result["fields"].get("depart_at") == "2026-11-28T14:00:00",
                       "the repaired datetime was not taken: %r" % result["fields"])
    problems += expect(result["ok"] is True, "expected ok=True, got %r" % result["errors"])
    return problems


@check("repair-that-omits-the-broken-field-changes-nothing")
def check_no_improvement_is_rejected():
    result, client = recognise([
        "train", {"train_no": "G102", "depart_at": "两点半"}, {"train_no": "G102"}])
    problems = expect(client.calls == 3, "the repair round was not attempted: %d calls"
                      % client.calls)
    problems += expect(result["ok"] is False, "an unimproved result was accepted")
    problems += expect(any("depart_at" in e for e in result["errors"]),
                       "the unrepairable datetime stopped being an error: %r" % result["errors"])
    problems += expect(
        any("did not improve" in w for w in result["warnings"]),
        "rejecting a repair must say so: %r" % result["warnings"])
    problems += expect(result["fields"].get("train_no") == "G102",
                       "the original fields were damaged by a rejected repair: %r"
                       % result["fields"])
    return problems


@check("repair-that-breaks-a-good-field-is-rejected")
def test_repair_introducing_error():
    result, _ = recognise([
        "train", {"train_no": "G102", "depart_at": "两点半"},
        {"depart_at": "2026-11-28T14:00:00", "arrive_at": "五点半"}])
    problems = expect("arrive_at" not in result["fields"],
                      "a rejected repair leaked its new field into the card: %r"
                      % result["fields"])
    problems += expect(result["ok"] is False,
                       "a repair with no net improvement was accepted: %r" % result["errors"])
    problems += expect(result["fields"].get("depart_at") == "两点半",
                       "the original fields were damaged by a rejected repair: %r"
                       % result["fields"])
    return problems


@check("a-net-improvement-is-accepted")
def check_net_improvement():
    result, _ = recognise([
        "train",
        {"train_no": "G102", "depart_at": "两点半", "arrive_at": "五点半"},
        {"depart_at": "2026-11-28T14:00:00", "arrive_at": "2026-11-28T18:00:00"}])
    problems = expect(result["ok"] is True, "expected ok=True, got %r" % result["errors"])
    problems += expect(result["fields"].get("arrive_at") == "2026-11-28T18:00:00",
                       "the second repaired datetime was not taken: %r" % result["fields"])
    problems += expect(result["fields"].get("train_no") == "G102",
                       "the repair round cost the card its train_no: %r" % result["fields"])
    return problems


@check("repair-transport-failure-keeps-the-original-result")
def check_repair_transport_failure():
    result, client = recognise([
        "train", dict(TRAIN_FIRST), ArkError("network: timed out")])
    problems = expect(client.calls == 3, "expected the repair call to be attempted")
    problems += expect(result["ok"] is False, "a failed repair was accepted as ok")
    problems += expect(any("depart_at" in e for e in result["errors"]),
                       "the original structural error was lost: %r" % result["errors"])
    problems += expect(any("repair failed" in w for w in result["warnings"]),
                       "a failed repair must say so: %r" % result["warnings"])
    problems += expect(result["fields"].get("train_no") == "G102",
                       "a failed repair damaged the fields: %r" % result["fields"])
    return problems


@check("unwrappable-repair-payload-keeps-the-original-result")
def check_repair_bad_payload():
    result, _ = recognise(["train", {"train_no": "G102", "depart_at": "两点半"},
                           "[1, 2, 3]"])
    problems = expect(result["ok"] is False, "an unwrappable repair was accepted")
    problems += expect(any("repair failed" in w and "JSON object" in w
                           for w in result["warnings"]),
                       "the unwrappable payload was not reported: %r" % result["warnings"])
    problems += expect(result["fields"].get("train_no") == "G102",
                       "an unwrappable repair damaged the fields: %r" % result["fields"])
    return problems


SERVED_OBJECT_SCENARIOS = [
    ["train", dict(TRAIN_FIRST), dict(TRAIN_DATE_ONLY)],
    ["train", dict(TRAIN_FIRST), {"train_no": "", "depart_at": "2026-11-28T14:00:00"}],
    ["train", {"train_no": "G102", "depart_at": "两点半"}, {"train_no": "G102"}],
    ["train", {"train_no": "G102", "depart_at": "两点半"},
     {"depart_at": "2026-11-28T14:00:00", "arrive_at": "五点半"}],
    ["train", {"train_no": "G102", "depart_at": "两点半", "arrive_at": "五点半"},
     {"depart_at": "2026-11-28T14:00:00", "arrive_at": "2026-11-28T18:00:00"}],
    ["subscription", {"service": "腾讯视频", "cycle": "biweekly", "price": "\uffe525.00"},
     {"service": "腾讯视频", "cycle": "monthly"}],
    ["movie", {"title": "哪吒2", "start_at": "晚上八点", "duration_min": "一百分钟"},
     {"start_at": "2026-11-27T20:00:00"}],
    ["train", dict(TRAIN_FIRST), ArkError("network: timed out")],
]


@check("the-served-object-is-the-one-that-was-validated")
def check_served_object_invariant():
    problems = []
    for index, responses in enumerate(SERVED_OBJECT_SCENARIOS):
        result, _ = recognise(responses, image=b"invariant-%d" % index)
        leftover = structural(result["type"], result["fields"]) \
            if result["type"] in SPEC else []
        if result["ok"] and leftover:
            problems.append("scenario %d: ok=True but the served fields still have "
                            "structural errors %r" % (index, leftover))
        if not result["ok"] and not result["errors"]:
            problems.append("scenario %d: ok=False with no errors reported" % index)
        if result["ok"] and result["errors"]:
            problems.append("scenario %d: ok=True while errors=%r" % (index, result["errors"]))
    return problems


@check("missing-required-alone-never-pays-for-repair")
def check_missing_is_not_repaired():
    result, client = recognise(["train", {"from_station": "上海虹桥"}])
    problems = expect(client.calls == 2,
                      "a missing required field bought a repair round: %d calls" % client.calls)
    problems += expect(result["ok"] is True,
                       "a card the screenshot genuinely lacks a field for was failed: %r"
                       % result["errors"])
    problems += expect(any("accepted without" in w for w in result["warnings"]),
                       "the downgraded missing field was not reported: %r" % result["warnings"])
    return problems


@check("a-repair-that-fills-a-missing-field-is-not-reported-as-missing")
def check_filled_field_not_reported_missing():
    result, _ = recognise([
        "train",
        {"from_station": "上海虹桥", "depart_at": "两点半"},
        {"train_no": "G102", "depart_at": "2026-11-28T14:00:00"}])
    problems = expect(result["fields"].get("train_no") == "G102",
                      "the repair's new required field was dropped: %r" % result["fields"])
    problems += expect(result["ok"] is True,
                       "a complete card was reported as failed: %r" % result["errors"])
    problems += expect(
        not any("accepted without" in w for w in result["warnings"]),
        "the response reports a field as missing while serving it: %r" % result["warnings"])
    return problems


@check("every-type-splits-its-own-errors-the-same-way")
def check_split_matches_validate():
    problems = []
    for pass_type in PASS_TYPES:
        errors = validate(pass_type, {})
        structural_errors, missing = split_errors(errors)
        if structural_errors:
            problems.append("%s: an empty object produced structural errors %r "
                            "(each one buys a repair round)" % (pass_type, structural_errors))
        if len(missing) != len(errors):
            problems.append("%s: split lost errors: %r -> %r + %r"
                            % (pass_type, errors, structural_errors, missing))
        spec_required = len(SPEC[pass_type]["required"])
        if len(missing) != spec_required:
            problems.append("%s: expected %d missing-required errors, got %d"
                            % (pass_type, spec_required, len(missing)))
    problems += expect(MISSING_PREFIX == "missing required field",
                       "the prefix validate() emits and the prefix the pipeline "
                       "splits on have drifted apart: %r" % MISSING_PREFIX)
    return problems


@check("the-second-read-is-a-union-that-never-blanks")
def check_merge_unit():
    original = {"a": "1", "b": "", "c": "3"}
    repaired = {"a": "2", "c": None, "d": "4"}
    before = (dict(original), dict(repaired))
    merged = merge_reread(original, repaired)
    problems = expect(merged == {"a": "2", "b": "", "c": "3", "d": "4"},
                      "unexpected merge result: %r" % merged)
    problems += expect((original, repaired) == before,
                       "merge_reread mutated its inputs: %r %r" % (original, repaired))
    problems += expect(merge_reread({}, {"a": "1"}) == {"a": "1"},
                       "an empty original lost the repair payload")
    problems += expect(merge_reread({"a": "1"}, {}) == {"a": "1"},
                       "an empty repair wiped the original")
    return problems


@check("the-cached-copy-is-the-complete-card")
def check_cache_not_poisoned():
    with TempCache() as directory:
        image = b"repair-cache-image"
        first, _ = recognise(["train", dict(TRAIN_FIRST), dict(TRAIN_DATE_ONLY)],
                             image=image, cache_dir=directory)
        second, second_client = recognise(["train"], image=image, cache_dir=directory)
        problems = expect(first["cache_hit"] is False and second["cache_hit"] is True,
                          "the second look did not come from cache")
        problems += expect(second_client.calls == 0,
                           "the cached look paid for %d model calls" % second_client.calls)
        problems += expect(second["fields"] == first["fields"],
                           "the cached card is not the card that was served: %r vs %r"
                           % (second["fields"], first["fields"]))
        problems += expect(second["fields"].get("train_no") == "G102",
                           "the truncated card was cached: %r" % second["fields"])
        return problems


def run():
    print("pipeline repair contract:")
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
