"""Two-stage recognition pipeline: classify -> extract -> validate -> normalise."""

import hashlib
import json
import os
import time

import prompts
from ark import ArkError, encode_image
from passes import (PASS_TYPES, SPEC, TYPE_LABELS, is_blank, normalise_fields,
                    validate)

UNKNOWN = "unknown"

MISSING_PREFIX = "missing required field"

# Bump whenever stored results must be invalidated (e.g. a fix that changes
# what a correct result looks like). Old cache files simply stop matching.
CACHE_VERSION = "passcard-cache-v2"


def resolve_type(raw):
    """Models rarely emit a bare identifier. Map whatever came back onto a type."""
    if not isinstance(raw, str):
        return None
    text = raw.strip().lower().strip("\"'`。.，,：: \n\t")
    if not text:
        return None
    if text in PASS_TYPES:
        return text
    if text == UNKNOWN or "都不是" in text or "没有凭证" in text:
        return UNKNOWN
    for candidate in PASS_TYPES:
        if candidate in text:
            return candidate
    for candidate, label in TYPE_LABELS.items():
        if label.lower() in text:
            return candidate
    return None


def unwrap(raw):
    """Accept both {fields...} and {type, fields} shapes."""
    if not isinstance(raw, dict):
        raise ArkError("model returned %s, expected object" % type(raw).__name__)
    if "fields" in raw and isinstance(raw["fields"], dict):
        declared = resolve_type(str(raw.get("type", "")))
        return declared, raw["fields"]
    return None, raw


def split_errors(errors):
    """A missing required field means the screenshot genuinely lacks it. Sending
    that to repair makes the model invent values to fill the gap (a fabricated
    train number was observed), so only structural problems (bad dates, enums,
    numbers) earn a repair round; missing fields are downgraded to warnings."""
    structural = [e for e in errors if not e.startswith(MISSING_PREFIX)]
    missing = [e for e in errors if e.startswith(MISSING_PREFIX)]
    return structural, missing


def merge_reread(original, reread):
    """Both paid second reads -- the typed re-extract after a fallback and the
    repair round -- are prompted to omit whatever the screenshot does not show,
    so a key they dropped or blanked keeps the value the first read got.
    Accepting the second object wholesale let one paid call delete a correct
    train_no / seat / price, and the truncated card was then cached as a hit."""
    merged = dict(original)
    merged.update({key: value for key, value in reread.items()
                   if not is_blank(value)})
    return merged


def omitted_keys(original, reread):
    return sorted(key for key, value in original.items()
                  if not is_blank(value) and is_blank(reread.get(key)))


class RecognitionPipeline:
    def __init__(self, client, cache_dir=None, cache_ttl=86400, repair=True):
        self.client = client
        self.cache_dir = cache_dir
        self.cache_ttl = cache_ttl
        self.repair = repair

    def _cache_path(self, digest):
        if not self.cache_dir:
            return None
        return os.path.join(self.cache_dir, CACHE_VERSION + "-" + digest + ".json")

    def _cache_get(self, digest):
        path = self._cache_path(digest)
        if not path or not os.path.exists(path):
            return None
        age = time.time() - os.path.getmtime(path)
        if age < 0 or age > self.cache_ttl:
            return None
        try:
            with open(path, encoding="utf-8") as handle:
                cached = json.load(handle)
        except (OSError, ValueError):
            return None
        # A half-written or hand-edited cache file must degrade to a miss: if it
        # reached recognize() the same screenshot would fail forever.
        if not isinstance(cached, dict) or not cached.get("type"):
            return None
        return cached

    def _cache_put(self, digest, result):
        path = self._cache_path(digest)
        if not path:
            return
        tmp = path + ".tmp"
        try:
            os.makedirs(self.cache_dir, exist_ok=True)
            with open(tmp, "w", encoding="utf-8") as handle:
                json.dump(result, handle, ensure_ascii=False)
            os.replace(tmp, path)
        except (OSError, ValueError, TypeError):
            # The cache is an optimisation; a full disk or an unwritable
            # directory must not discard a result the model was already paid for.
            try:
                os.remove(tmp)
            except OSError:
                pass

    def recognize(self, image_bytes, mime="image/jpeg"):
        digest = hashlib.sha256(image_bytes).hexdigest()
        cached = self._cache_get(digest)
        if cached is not None:
            cached = dict(cached)
            cached["cache_hit"] = True
            cached["model_calls"] = 0
            cached["tokens"] = {}
            cached["elapsed_ms"] = 0
            return cached

        started = time.perf_counter()
        snapshot = (getattr(self.client, "calls", 0),
                    dict(getattr(self.client, "total_usage", {}) or {}))
        data_url = encode_image(image_bytes, mime)
        fallback_used = False
        fields = None
        warnings = []

        pass_type = resolve_type(self.client.complete_text(
            prompts.CLASSIFY_SYSTEM, prompts.CLASSIFY_USER, data_url,
            max_tokens=16))

        if pass_type is None:
            fallback_used = True
            warnings.append("classifier output unresolvable, used fallback prompt")
            try:
                declared, fields = unwrap(self.client.complete_json(
                    prompts.FALLBACK_SYSTEM, prompts.FALLBACK_USER, data_url))
            except ArkError as exc:
                return self._finish(digest, UNKNOWN, {}, [str(exc)], warnings,
                                    started, snapshot, fallback_used,
                                    fatal=True)
            pass_type = declared or UNKNOWN
            if declared is None:
                warnings.append("fallback did not declare a type")

        if pass_type == UNKNOWN:
            return self._finish(digest, UNKNOWN, {}, [], warnings, started,
                                snapshot, fallback_used)

        if pass_type not in SPEC:
            warnings.append("type %r is not in catalogue, treating as unknown"
                            % pass_type)
            return self._finish(digest, UNKNOWN, {}, [], warnings, started,
                                snapshot, fallback_used)

        fallback_fields = None
        if fields is not None:
            if not validate(pass_type, fields):
                return self._finish(digest, pass_type, fields, [], warnings,
                                    started, snapshot, fallback_used)
            warnings.append("fallback result failed validation, "
                            "retrying with the typed prompt")
            fallback_fields = fields
            fields = None

        reread_failed = False
        try:
            _, reread = unwrap(self.client.complete_json(
                prompts.extract_system(pass_type),
                prompts.extract_user(pass_type), data_url))
        except ArkError as exc:
            # Worth keeping only if the fallback actually read something: an
            # empty card would come back ok=True with nothing on it, which is
            # worse than the transport error the phone can explain.
            keep = bool(fallback_fields) and any(
                not is_blank(value) for value in fallback_fields.values())
            if not keep:
                return self._finish(digest, pass_type, {}, [str(exc)], warnings,
                                    started, snapshot, fallback_used, fatal=True)
            # The fallback already read a card worth showing, so blanking it
            # because the second read timed out turned three paid calls into an
            # empty one. The verdict comes from the data instead, and no repair
            # round is spent on top of a transport failure.
            warnings.append("typed re-read failed, kept the fallback: %s" % exc)
            fields = fallback_fields
            reread_failed = True
        else:
            fields = reread
            if fallback_fields is not None:
                fields = merge_reread(fallback_fields, reread)
                dropped = omitted_keys(fallback_fields, reread)
                if dropped:
                    warnings.append("typed re-read omitted %s, kept the fallback"
                                    % ", ".join(dropped))

        errors = validate(pass_type, fields)
        if errors:
            structural, missing = split_errors(errors)
            if structural and self.repair and not reread_failed:
                try:
                    _, repaired = unwrap(self.client.complete_json(
                        prompts.extract_system(pass_type),
                        prompts.repair_user(pass_type, structural), data_url))
                    # Judge the object that will actually be served: merging
                    # first is what makes "fewer structural errors" mean the
                    # card the phone gets is better, not just the raw payload.
                    candidate = merge_reread(fields, repaired)
                    candidate_errors = validate(pass_type, candidate)
                    candidate_structural, candidate_missing = split_errors(
                        candidate_errors)
                    if len(candidate_structural) < len(structural):
                        dropped = omitted_keys(fields, repaired)
                        if dropped:
                            warnings.append(
                                "repair omitted %s, kept the first extraction"
                                % ", ".join(dropped))
                        fields = candidate
                        structural = candidate_structural
                        missing = candidate_missing
                    else:
                        warnings.append("repair attempt did not improve result")
                except ArkError as exc:
                    warnings.append("repair failed: %s" % exc)
            warnings.extend("accepted without %s" % e.split(MISSING_PREFIX + " ", 1)[-1]
                            for e in missing)
            errors = structural

        return self._finish(digest, pass_type, fields, errors, warnings, started,
                            snapshot, fallback_used)

    def _finish(self, digest, pass_type, fields, errors, warnings, started,
                snapshot, fallback_used, fatal=False):
        if not fatal and pass_type in SPEC:
            fields, norm_warnings = normalise_fields(pass_type, fields)
            warnings.extend(norm_warnings)
        calls_before, usage_before = snapshot
        usage_now = getattr(self.client, "total_usage", {}) or {}
        tokens = {key: usage_now.get(key, 0) - usage_before.get(key, 0)
                  for key in set(usage_now) | set(usage_before)}
        result = {
            "type": pass_type,
            "type_label": TYPE_LABELS.get(pass_type, "未识别"),
            "fields": fields,
            "errors": errors,
            "warnings": warnings,
            "fallback_used": fallback_used,
            "image_sha256": digest,
            "model_calls": max(getattr(self.client, "calls", 0) - calls_before, 0),
            "tokens": {k: v for k, v in sorted(tokens.items()) if v},
            "elapsed_ms": int((time.perf_counter() - started) * 1000),
            "cache_hit": False,
            "ok": not errors and not fatal,
        }
        if result["ok"]:
            self._cache_put(digest, result)
        return result
