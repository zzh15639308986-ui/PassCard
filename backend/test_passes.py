"""Offline contract tests for passes.py field coercion.

validate() decides whether a card is good enough to show, and normalise_fields()
decides what the phone receives. They are two halves of one contract: if they
disagree about a value, the pipeline pays for a repair round and then marks a
perfectly readable card as failed. Every check here pins both halves together.

Runs fully offline, no Ark key, no network. Same harness style as
test_server.py / test_ark.py; console output is ASCII-only.
"""

import os
import sys
from datetime import datetime

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from passes import (DATETIME_FIELDS, NUMBER_FIELDS, PASS_TYPES, SPEC,
                    _CN_DATETIME_FORMATS, normalise_fields, parse_datetime,
                    parse_number, validate)


def expect(condition, message):
    return [] if condition else [message]


def raises_value_error(fn):
    """True only for ValueError: an OSError escaping here becomes a bare 500."""
    try:
        fn()
    except ValueError:
        return True
    except Exception:
        return False
    return False


CHECKS = []


def check(name):
    def wrap(fn):
        CHECKS.append((name, fn))
        return fn
    return wrap


def plausible(field, enums=()):
    if field in DATETIME_FIELDS:
        return "2026-12-01T08:00:00"
    if field in NUMBER_FIELDS:
        return "39.9"
    if enums:
        return enums[0]
    return "\u6837\u4f8b"


@check("currency-text-agrees-between-validate-and-normalise")
def check_currency_symmetry():
    problems = []
    samples = ["39.9", "\u00a539.9", "\uffe539.9", "1,280", "\uffe51,280",
               " 42 ", "\u00a5 1,280"]
    for text in samples:
        errors = [e for e in validate("show", {"title": "T", "start_at": "2026-12-01T20:00",
                                               "price": text})
                  if "not a number" in e]
        fields, warnings = normalise_fields(
            "show", {"title": "T", "start_at": "2026-12-01T20:00", "price": text})
        coerced = fields.get("price")
        problems += expect(
            not errors and isinstance(coerced, float) and not warnings,
            "price %r: validate said %r but normalise produced %r with warnings %r"
            % (text, errors, coerced, warnings))
        problems += expect(coerced == parse_number(text),
                           "price %r: normalise gave %r, parse_number gave %r"
                           % (text, coerced, parse_number(text)))
    return problems


@check("non-numeric-price-rejected-by-both-halves")
def check_bad_number():
    problems = []
    for value in ["90 min", "\u514d\u8d39", "abc", "\u7ea6\u4e09\u5341"]:
        errors = [e for e in validate("show", {"title": "T",
                                               "start_at": "2026-12-01T20:00",
                                               "price": value})
                  if "not a number" in e]
        fields, warnings = normalise_fields(
            "show", {"title": "T", "start_at": "2026-12-01T20:00", "price": value})
        problems += expect(bool(errors), "price %r should be rejected by validate" % value)
        problems += expect(any("not a number" in w for w in warnings),
                           "price %r should warn in normalise, got %r" % (value, warnings))
        problems += expect(fields.get("price") == value,
                           "price %r should be kept verbatim, got %r" % (value, fields.get("price")))
    return problems


@check("blank-optional-fields-cost-nothing")
def check_blank_optionals():
    """A blank optional field is dropped by normalise_fields, so validate must
    stay quiet: a structural error here buys a repair round and can turn a
    readable card into ok=False."""
    problems = []
    blanks = ["", "   ", "\t", None]
    cases = [("train", {"train_no": "G1", "depart_at": "2026-12-01T08:00",
                        "arrive_at": None}),
             ("subscription", {"service": "X", "price": None,
                               "trial_ends_at": None, "cycle": None,
                               "status": None}),
             ("show", {"title": "T", "start_at": "2026-12-01T20:00",
                       "price": None}),
             ("movie", {"title": "T", "start_at": "2026-12-01T20:00",
                        "duration_min": None})]
    for pass_type, base in cases:
        for blank in blanks:
            fields = {k: (blank if v is None else v) for k, v in base.items()}
            try:
                errors = validate(pass_type, fields)
            except Exception as exc:
                return ["validate raised %s: %s" % (type(exc).__name__, exc)]
            problems += expect(errors == [],
                               "%s with blank optionals %r reported %r"
                               % (pass_type, blank, errors))
    problems += expect(validate("train", {"train_no": "", "depart_at": "  "})
                       == ["missing required field 'train_no'",
                           "missing required field 'depart_at'"],
                       "blank REQUIRED fields must still be reported, got %r"
                       % validate("train", {"train_no": "", "depart_at": "  "}))
    return problems


@check("epoch-seconds-still-parse")
def check_epoch_seconds():
    problems = []
    parsed = parse_datetime(1764300000)
    problems += expect(isinstance(parsed, datetime),
                       "epoch seconds did not parse, got %r" % parsed)
    problems += expect(validate("train", {"train_no": "G1",
                                          "depart_at": 1764300000}) == [],
                       "epoch seconds reported as invalid")
    fields, warnings = normalise_fields("train", {"train_no": "G1",
                                                  "depart_at": 1764300000})
    problems += expect(fields.get("depart_at") == parsed.isoformat(),
                       "epoch seconds normalised to %r, expected %r"
                       % (fields.get("depart_at"), parsed.isoformat()))
    problems += expect(not warnings, "epoch seconds warned: %r" % warnings)
    return problems


@check("epoch-milliseconds-is-a-value-error-not-an-oserror")
def check_epoch_millis():
    problems = []
    millis = 1764300000000
    problems += expect(raises_value_error(lambda: parse_datetime(millis)),
                       "parse_datetime(%d) must raise ValueError, not OSError" % millis)
    try:
        errors = validate("train", {"train_no": "G1", "depart_at": millis})
    except Exception as exc:
        return ["validate raised %s: %s" % (type(exc).__name__, exc)]
    problems += expect(any("depart_at" in e for e in errors),
                       "epoch millis must be reported as a datetime error, got %r" % errors)
    try:
        fields, warnings = normalise_fields("train", {"train_no": "G1",
                                                      "depart_at": millis})
    except Exception as exc:
        return problems + ["normalise_fields raised %s: %s" % (type(exc).__name__, exc)]
    problems += expect(fields.get("depart_at") == millis,
                       "unparseable timestamp should be kept verbatim, got %r"
                       % fields.get("depart_at"))
    problems += expect(any("depart_at" in w for w in warnings),
                       "unparseable timestamp should warn, got %r" % warnings)
    return problems


@check("out-of-range-numbers-rejected")
def check_out_of_range():
    problems = []
    for value in [1e18, -1e18, float("inf"), float("-inf"), float("nan"), -1,
                  4102444801]:
        problems += expect(raises_value_error(lambda v=value: parse_datetime(v)),
                           "parse_datetime(%r) must raise ValueError" % value)
        try:
            validate("train", {"train_no": "G1", "depart_at": value})
            normalise_fields("train", {"train_no": "G1", "depart_at": value})
        except Exception as exc:
            problems.append("depart_at=%r raised %s: %s"
                            % (value, type(exc).__name__, exc))
    return problems


@check("bool-is-not-a-timestamp")
def check_bool_timestamp():
    problems = []
    for value in (True, False):
        problems += expect(raises_value_error(lambda v=value: parse_datetime(v)),
                           "parse_datetime(%r) must raise ValueError" % value)
        errors = validate("train", {"train_no": "G1", "depart_at": value})
        problems += expect(any("depart_at" in e for e in errors),
                           "depart_at=%r must not pass as a 1970 date, got %r"
                           % (value, errors))
    return problems


@check("junk-datetimes-never-raise")
def check_junk_datetimes():
    problems = []
    junk = [{}, [], {"a": 1}, b"bytes", "\u4e0d\u662f\u65e5\u671f",
            "2026-13-45T99:99", "   ", "\u660e\u5929\u4e0b\u5348"]
    for value in junk:
        for field in sorted(DATETIME_FIELDS):
            try:
                validate("subscription", {"service": "X", field: value})
                normalise_fields("subscription", {"service": "X", field: value})
            except Exception as exc:
                problems.append("%s=%r raised %s: %s"
                                % (field, value, type(exc).__name__, exc))
                return problems
    return problems


@check("chinese-datetime-formats-all-parse")
def check_cn_formats():
    problems = []
    samples = {
        "%Y\u5e74%m\u6708%d\u65e5 %H:%M": "2026\u5e7412\u670801\u65e5 08:30",
        "%Y\u5e74%m\u6708%d\u65e5%H:%M": "2026\u5e7412\u670801\u65e508:30",
        "%Y\u5e74%m\u6708%d\u65e5": "2026\u5e7412\u670801\u65e5",
        "%Y/%m/%d %H:%M": "2026/12/01 08:30",
        "%Y/%m/%d": "2026/12/01",
        "%Y-%m-%d %H:%M": "2026-12-01 08:30",
        "%Y-%m-%d": "2026-12-01",
        "%m\u6708%d\u65e5 %H:%M": "12\u670801\u65e5 08:30",
    }
    problems += expect(set(samples) <= set(_CN_DATETIME_FORMATS),
                       "format table lost entries: %r"
                       % (set(samples) - set(_CN_DATETIME_FORMATS),))
    for fmt, text in samples.items():
        try:
            parsed = parse_datetime(text)
        except ValueError as exc:
            problems.append("%r no longer parses: %s" % (text, exc))
            continue
        problems += expect(parsed == datetime.strptime(text, fmt),
                           "%r parsed to %r, expected %r"
                           % (text, parsed, datetime.strptime(text, fmt)))
    bare = parse_datetime("08:30")
    today = datetime.now()
    problems += expect((bare.year, bare.month, bare.day)
                       == (today.year, today.month, today.day),
                       "a bare HH:MM must land on today, got %r" % bare)
    return problems


@check("datetime-normalised-to-iso-8601")
def check_iso_output():
    problems = []
    fields, warnings = normalise_fields(
        "train", {"train_no": "G102", "depart_at": "2026\u5e7411\u670828\u65e5 14:30"})
    problems += expect(fields.get("depart_at") == "2026-11-28T14:30:00",
                       "got %r" % fields.get("depart_at"))
    problems += expect(not warnings, "unexpected warnings %r" % warnings)
    return problems


@check("every-pass-type-normalises-and-validates-clean")
def check_per_type_roundtrip():
    problems = []
    for pass_type in PASS_TYPES:
        spec = SPEC[pass_type]
        fields = {}
        for key in list(spec["required"]) + list(spec.get("optional", [])):
            fields[key] = plausible(key, spec.get("enums", {}).get(key, ()))
        problems += expect(validate(pass_type, dict(fields)) == [],
                           "%s: a fully populated card was rejected: %r"
                           % (pass_type, validate(pass_type, dict(fields))))
        out, warnings = normalise_fields(pass_type, dict(fields))
        problems += expect(not warnings, "%s: normalise warned %r" % (pass_type, warnings))
        for key, value in fields.items():
            if key in DATETIME_FIELDS:
                want = parse_datetime(value).isoformat()
            elif key in NUMBER_FIELDS:
                want = parse_number(value)
            else:
                want = value
            problems += expect(out.get(key) == want,
                               "%s.%s: expected %r, got %r"
                               % (pass_type, key, want, out.get(key)))
        problems += expect(validate(pass_type, out) == [],
                           "%s: normalised output no longer validates: %r"
                           % (pass_type, validate(pass_type, out)))
    return problems


@check("unknown-empty-and-none-fields-handled")
def check_field_filtering():
    problems = []
    raw = {"train_no": " G102 ", "depart_at": "2026-12-01T08:00",
           "seat": None, "gate": "   ", "colour": "red", "brand": None}
    out, warnings = normalise_fields("train", raw)
    problems += expect(out.get("train_no") == "G102",
                       "strings must be stripped, got %r" % out.get("train_no"))
    problems += expect("seat" not in out and "gate" not in out,
                       "None/blank values must be skipped, got %r" % out)
    problems += expect("colour" not in out,
                       "unknown field must be dropped, got %r" % out.get("colour"))
    problems += expect(any("colour" in w for w in warnings),
                       "dropping an unknown field must warn, got %r" % warnings)
    problems += expect("brand" not in out and not any("brand" in w for w in warnings),
                       "a None common-optional must be skipped silently, got %r / %r"
                       % (out, warnings))
    problems += expect(validate("train", {"train_no": "", "depart_at": None}),
                       "blank required fields must be reported missing")
    return problems


@check("enum-violation-stays-a-structural-error")
def check_bad_enum():
    """A bad enum is the one structural error that should still buy a repair
    round; case must not matter and a blank must not count as a violation."""
    problems = []
    errors = validate("subscription", {"service": "X", "cycle": "biweekly"})
    problems += expect(len(errors) == 1 and "cycle" in errors[0],
                       "bad enum not reported: %r" % errors)
    problems += expect(not errors[0].startswith("missing required field"),
                       "a bad enum must stay structural so repair runs: %r" % errors)
    problems += expect(validate("subscription", {"service": "X",
                                                 "cycle": "MONTHLY",
                                                 "status": "Active"}) == [],
                       "enum matching must be case-insensitive")
    for blank in ["", "   ", None]:
        problems += expect(validate("subscription", {"service": "X",
                                                     "cycle": blank}) == [],
                           "blank cycle %r reported %r"
                           % (blank, validate("subscription",
                                              {"service": "X", "cycle": blank})))
    return problems


def run():
    print("passes coercion contract:")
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
