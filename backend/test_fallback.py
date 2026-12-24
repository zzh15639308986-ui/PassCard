"""Offline contract tests for the pipeline's fallback -> typed re-read edge.

When the classifier answer cannot be resolved, the pipeline asks a generic
fallback prompt, and if that card fails validation it pays for one more read
with the typed prompt. That third call is deliberately kept even when the only
problem is a missing required field: the fallback prompt never lists the
required fields, so an omission there is a reason to ask again -- the opposite
of the repair round, where the model has already seen the field list and is
told to leave absent fields out.

What both paid second reads must never do is delete what the first read got.
Serving the second object wholesale let one call reduce a fully-read train card
to a bare datetime, report ok=True, and cache the truncated card for 24h; a
transport failure on the second read blanked it just the same.

The invariant every check here serves: a second paid read may only add or
correct, never remove -- and a failure to read again keeps the card in hand.

Runs fully offline: fake client, no Ark key, no network. Reuses the harness
from test_repair.py because both files pin the same policy on the same module;
console output is ASCII-only.
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from ark import ArkError
from passes import DATETIME_FIELDS, PASS_TYPES, SPEC, validate
from pipeline import MISSING_PREFIX, merge_reread, omitted_keys
from test_repair import TempCache, expect, recognise

GARBAGE = "完全看不出来这是什么图片"

# The fallback read the whole card but garbled the departure time.
BAD_DATE = {"train_no": "G102", "depart_at": "11月28日下午两点半",
            "from_station": "上海虹桥", "seat": "07车09F号"}
DATE_ONLY = {"depart_at": "2026-11-28T14:00:00"}
NO_TRAIN_NO = {"depart_at": "2026-11-28T14:00:00", "from_station": "上海虹桥",
               "seat": "07车09F号"}

CHECKS = []


def check(name):
    def wrap(fn):
        CHECKS.append((name, fn))
        return fn
    return wrap


def fallback(payload, reread, **kwargs):
    """One recognition whose classifier answer is unresolvable."""
    return recognise([GARBAGE, {"type": "train", "fields": payload}, reread],
                     **kwargs)


def structural(pass_type, fields):
    return [e for e in validate(pass_type, fields)
            if not e.startswith(MISSING_PREFIX)]


@check("a-partial-reread-cannot-shrink-the-fallback-card")
def check_keeps_fallback_fields():
    result, client = fallback(dict(BAD_DATE), dict(DATE_ONLY))
    problems = expect(client.calls == 3,
                      "expected one typed re-read, got %d calls" % client.calls)
    for key, value in BAD_DATE.items():
        if key == "depart_at":
            continue
        problems += expect(result["fields"].get(key) == value,
                           "the typed re-read cost the card its %s: %r"
                           % (key, result["fields"]))
    return problems


@check("the-reread-still-corrects-what-it-was-asked-to")
def check_takes_the_correction():
    result, _ = fallback(dict(BAD_DATE), dict(DATE_ONLY))
    problems = expect(result["fields"].get("depart_at") == "2026-11-28T14:00:00",
                      "the corrected datetime was not taken: %r"
                      % result["fields"].get("depart_at"))
    problems += expect(result["ok"] is True,
                       "a complete card was reported as failed: %r" % result["errors"])
    problems += expect(result["errors"] == [], "expected no errors, got %r" % result["errors"])
    return problems


@check("fields-the-reread-dropped-are-named-in-the-warnings")
def check_reports_dropped_fields():
    result, _ = fallback(dict(BAD_DATE), dict(DATE_ONLY))
    joined = " ".join(result["warnings"])
    problems = expect("typed re-read omitted" in joined,
                      "silently restoring fields hides a misbehaving model: %r"
                      % result["warnings"])
    for key in ("train_no", "from_station", "seat"):
        problems += expect(key in joined,
                           "warning does not name the restored field %s: %r" % (key, joined))
    return problems


@check("a-blank-from-the-reread-cannot-wipe-a-read-field")
def check_blank_does_not_overwrite():
    result, _ = fallback(dict(BAD_DATE),
                         {"train_no": "", "depart_at": "2026-11-28T14:00:00"})
    problems = expect(result["fields"].get("train_no") == "G102",
                      "a blank train_no from the re-read overwrote a good one: %r"
                      % result["fields"])
    problems += expect(result["fields"].get("seat") == "07车09F号",
                       "a key the re-read omitted was deleted: %r" % result["fields"])
    return problems


@check("a-missing-required-field-still-buys-a-typed-reread")
def check_missing_field_is_reasked():
    # The deliberate difference from the repair round: this prompt never listed
    # train_no, so the omission is not evidence the screenshot lacks it.
    result, client = fallback(dict(NO_TRAIN_NO), dict(NO_TRAIN_NO))
    problems = expect(client.calls == 3,
                      "the typed re-read was skipped: %d calls" % client.calls)
    problems += expect(any("retrying with the typed prompt" in w
                           for w in result["warnings"]),
                       "the re-read was not reported: %r" % result["warnings"])
    problems += expect(result["ok"] is True,
                       "a card the screenshot lacks a field for was failed: %r"
                       % result["errors"])
    return problems


@check("a-reread-that-finds-the-missing-field-pays-for-itself")
def check_reread_recovers_field():
    result, _ = fallback(dict(NO_TRAIN_NO),
                         dict(NO_TRAIN_NO, train_no="G102"))
    problems = expect(result["fields"].get("train_no") == "G102",
                      "the recovered required field was dropped: %r" % result["fields"])
    problems += expect(
        not any("accepted without" in w for w in result["warnings"]),
        "the response reports a field as missing while serving it: %r" % result["warnings"])
    problems += expect(result["ok"] is True, "expected ok=True, got %r" % result["errors"])
    return problems


@check("a-failed-reread-keeps-the-readable-card")
def check_transport_failure_keeps_card():
    result, client = fallback(dict(BAD_DATE), ArkError("network: timed out"))
    problems = expect(client.calls == 3,
                      "expected the failed re-read to be the last call, got %d"
                      % client.calls)
    problems += expect(result["fields"].get("train_no") == "G102",
                       "a timed-out re-read blanked a readable card: %r" % result["fields"])
    problems += expect(result["fields"].get("seat") == "07车09F号",
                       "a timed-out re-read blanked a readable card: %r" % result["fields"])
    problems += expect(any("typed re-read failed" in w for w in result["warnings"]),
                       "the failed re-read was not reported: %r" % result["warnings"])
    problems += expect(any("depart_at" in e for e in result["errors"]),
                       "the verdict stopped naming the real data problem: %r"
                       % result["errors"])
    problems += expect(result["ok"] is False,
                       "a card with an unparseable datetime was accepted")
    return problems


@check("a-failed-reread-does-not-then-buy-a-repair-round")
def test_no_repair_after_transport_failure():
    result, client = fallback(dict(BAD_DATE), ArkError("network: timed out"))
    problems = expect(client.calls == 3,
                      "a transport failure was followed by another paid call: %d"
                      % client.calls)
    problems += expect(not any("repair" in w for w in result["warnings"]),
                       "a repair round ran after a transport failure: %r"
                       % result["warnings"])
    return problems


@check("a-failed-reread-with-nothing-in-hand-is-still-fatal")
def check_empty_fallback_stays_fatal():
    result, client = fallback({}, ArkError("network: timed out"))
    problems = expect(client.calls == 3, "expected %d calls" % client.calls)
    problems += expect(result["ok"] is False,
                       "an empty card was served as a success: %r" % result["fields"])
    problems += expect(result["fields"] == {},
                       "expected no fields, got %r" % result["fields"])
    problems += expect(any("timed out" in e for e in result["errors"]),
                       "the transport error was not reported: %r" % result["errors"])
    return problems


@check("a-blank-only-fallback-is-not-worth-keeping")
def check_blank_only_fallback_is_fatal():
    result, _ = fallback({"train_no": "", "seat": "  "},
                         ArkError("network: timed out"))
    problems = expect(result["ok"] is False,
                      "a card of blank values was served as a success")
    problems += expect(any("timed out" in e for e in result["errors"]),
                       "the transport error was not reported: %r" % result["errors"])
    return problems


@check("a-failed-typed-extract-without-fallback-is-unchanged")
def check_plain_extract_failure():
    result, client = recognise(["train", ArkError("network: timed out")])
    problems = expect(client.calls == 2, "expected %d calls, got %d" % (2, client.calls))
    problems += expect(result["ok"] is False, "a failed extraction was accepted")
    problems += expect(result["fields"] == {}, "expected no fields, got %r" % result["fields"])
    problems += expect(result["fallback_used"] is False,
                       "the typed path was reported as a fallback")
    return problems


@check("the-cached-copy-of-a-merged-card-is-complete")
def check_cache_holds_the_merged_card():
    with TempCache() as directory:
        image = b"fallback-cache-image"
        first, _ = fallback(dict(BAD_DATE), dict(DATE_ONLY), image=image,
                            cache_dir=directory)
        second, second_client = recognise([GARBAGE], image=image,
                                         cache_dir=directory)
        problems = expect(first["cache_hit"] is False and second["cache_hit"] is True,
                          "the second look did not come from cache")
        problems += expect(second_client.calls == 0,
                           "the cached look paid for %d model calls" % second_client.calls)
        problems += expect(second["fields"] == first["fields"],
                           "the cached card is not the card that was served: %r vs %r"
                           % (second["fields"], first["fields"]))
        problems += expect(second["fields"].get("train_no") == "G102",
                           "a truncated card was cached: %r" % second["fields"])
        return problems


@check("omitted-keys-is-exactly-what-the-merge-refused-to-lose")
def check_omitted_keys_unit():
    original = {"a": "1", "b": "2", "c": "", "d": None, "e": "5"}
    reread = {"a": "9", "b": "", "d": "4"}
    before = (dict(original), dict(reread))
    merged = merge_reread(original, reread)
    dropped = omitted_keys(original, reread)
    problems = expect(merged == {"a": "9", "b": "2", "c": "", "d": "4", "e": "5"},
                      "unexpected merge result: %r" % merged)
    problems += expect(dropped == ["b", "e"],
                       "unexpected omitted keys: %r" % dropped)
    problems += expect((original, reread) == before,
                       "the helpers mutated their inputs: %r %r" % (original, reread))
    for key in dropped:
        problems += expect(merged.get(key) == original.get(key),
                           "%r is reported as omitted but the merge lost it: %r"
                           % (key, merged))
    problems += expect(omitted_keys({}, {"a": "1"}) == [],
                       "an empty original reported omitted keys")
    return problems


@check("both-paid-second-reads-apply-the-same-merge")
def check_one_policy_two_edges():
    via_fallback, _ = fallback(dict(BAD_DATE), dict(DATE_ONLY))
    via_repair, _ = recognise(["train", dict(BAD_DATE), dict(DATE_ONLY)])
    problems = expect(via_fallback["fields"] == via_repair["fields"],
                      "the two paid second reads disagree: %r vs %r"
                      % (via_fallback["fields"], via_repair["fields"]))
    problems += expect(via_fallback["fields"].get("train_no") == "G102",
                       "neither edge kept the first read: %r" % via_fallback["fields"])
    problems += expect(any("kept" in w for w in via_fallback["warnings"])
                       and any("kept" in w for w in via_repair["warnings"]),
                       "one edge restored fields silently: %r / %r"
                       % (via_fallback["warnings"], via_repair["warnings"]))
    return problems


SERVED_OBJECT_SCENARIOS = [
    [dict(BAD_DATE), dict(DATE_ONLY)],
    [dict(BAD_DATE), {}],
    [dict(BAD_DATE), {"train_no": "", "depart_at": "2026-11-28T14:00:00"}],
    [dict(NO_TRAIN_NO), dict(NO_TRAIN_NO)],
    [dict(NO_TRAIN_NO), dict(NO_TRAIN_NO, train_no="G102")],
    [{}, dict(DATE_ONLY)],
    [{"train_no": "G102", "depart_at": "两点半", "arrive_at": "五点半"},
     {"depart_at": "2026-11-28T14:00:00", "arrive_at": "2026-11-28T18:00:00"}],
    [{"train_no": "G102", "depart_at": "两点半"}, ArkError("network: timed out")],
]


@check("the-served-object-is-the-one-that-was-validated")
def check_served_object_invariant():
    problems = []
    for index, (payload, reread) in enumerate(SERVED_OBJECT_SCENARIOS):
        # The trailing {} answers a repair round, which only some scenarios reach.
        result, _ = recognise([GARBAGE, {"type": "train", "fields": payload},
                               reread, {}],
                              image=b"fallback-invariant-%d" % index)
        leftover = structural(result["type"], result["fields"])
        if result["ok"] and leftover:
            problems.append("scenario %d: ok=True but the served fields still have "
                            "structural errors %r" % (index, leftover))
        if result["ok"] and result["errors"]:
            problems.append("scenario %d: ok=True while errors=%r" % (index, result["errors"]))
        if not result["ok"] and not result["errors"]:
            problems.append("scenario %d: ok=False with no errors reported" % index)
        for key, value in payload.items():
            if isinstance(value, str) and value.strip() and key not in result["fields"]:
                problems.append("scenario %d: the served card lost %r, which the "
                                "fallback had read as %r" % (index, key, value))
    return problems


@check("no-type-loses-its-required-fields-to-an-empty-reread")
def check_every_type_survives():
    problems = []
    for pass_type in PASS_TYPES:
        spec = SPEC[pass_type]
        keys = list(spec["required"]) + list(spec.get("optional", []))
        broken_key = next(key for key in keys if key in DATETIME_FIELDS)
        payload = {key: ("2026-11-28T14:00:00" if key in DATETIME_FIELDS else "值-%s" % key)
                   for key in spec["required"]}
        payload[broken_key] = "两点半"
        payload["location"] = "上海虹桥"
        result, client = recognise(
            [GARBAGE, {"type": pass_type, "fields": payload}, {}, {}],
            image=b"type-matrix-%s" % pass_type.encode("ascii"))
        if client.calls != 4:
            problems.append("%s: expected re-read + repair, got %d calls"
                            % (pass_type, client.calls))
        for key in list(spec["required"]) + ["location"]:
            if not result["fields"].get(key):
                problems.append("%s: the served card lost %r: %r"
                                % (pass_type, key, result["fields"]))
        if not any(broken_key in e for e in result["errors"]):
            problems.append("%s: the unparseable %s stopped being reported: %r"
                            % (pass_type, broken_key, result["errors"]))
        if result["ok"]:
            problems.append("%s: an unparseable datetime was accepted" % pass_type)
    return problems


def run():
    print("pipeline fallback contract:")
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
