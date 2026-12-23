from pathlib import Path
import shutil
import sys

ROOT = Path.cwd()


def replace_once(path: Path, old: str, new: str, label: str) -> None:
    source = path.read_text(encoding="utf-8")
    count = source.count(old)
    if count != 1:
        raise RuntimeError(f"{label}: expected exactly one matching block in {path}, found {count}. No files were changed.")
    path.write_text(source.replace(old, new, 1), encoding="utf-8", newline="")


def backup(path: Path) -> None:
    backup_path = path.with_suffix(path.suffix + ".bak_spatialfix")
    if not backup_path.exists():
        shutil.copy2(path, backup_path)


def main() -> int:
    files = {
        "v3": ROOT / "abstract_level/generation/level_design_spatial_composer_v3.gd",
        "v4": ROOT / "abstract_level/generation/level_design_spatial_composer_v4.gd",
        "test": ROOT / "tests/continuous_spatial_composer_regression_test.gd",
    }
    missing = [str(p.relative_to(ROOT)) for p in files.values() if not p.is_file()]
    if missing:
        print("Run this script from the project root. Missing files:")
        print("\n".join(missing))
        return 2

    originals = {key: path.read_text(encoding="utf-8") for key, path in files.items()}

    # V3: preserve the old fallback for legacy callers, but allow V4 to demand
    # a truthful continuous-solver failure and inspect every failed candidate.
    old_v3 = '''\tif selected_layout.is_empty():
\t\tvar legacy_result: Dictionary = LegacyComposerV2.compose(
\t\t\tdesign,
\t\t\tdemand,
\t\t\toptions
\t\t)
\t\tif bool(legacy_result.get("success", false)):
\t\t\tselected_layout = legacy_result.get("layout", {}).duplicate(true)
\t\t\tselected_layout["embedding_method"] = "legacy_orthogonal_fallback"
\t\t\tfloor_count = int(legacy_result.get("floor_count", 1))
\t\t\tresult.diagnostics["continuous_embedding"] = false
\t\t\tresult.diagnostics["legacy_fallback"] = true
\t\t\tresult.diagnostics["legacy_fallback_reason"] = first_failure
\t\t\tresult.diagnostics["legacy_diagnostics"] = legacy_result.get("diagnostics", {}).duplicate(true)
\t\telse:
\t\t\tresult.issues.append(
\t\t\t\t"Непрерывная композиция не прошла проверку (%s); совместимый ортогональный fallback также не сработал (%s)." % [
\t\t\t\t\tfirst_failure,
\t\t\t\t\t_join_issues(legacy_result.get("issues", []))
\t\t\t\t]
\t\t\t)
\t\t\treturn result
\telse:
\t\tresult.diagnostics["legacy_fallback"] = false
'''
    new_v3 = '''\tresult.diagnostics["continuous_success"] = not selected_layout.is_empty()
\tresult.diagnostics["continuous_failure_summary"] = []
\tfor candidate_summary: Dictionary in result.diagnostics.candidate_summaries:
\t\tif not bool(candidate_summary.get("success", false)):
\t\t\tresult.diagnostics.continuous_failure_summary.append({
\t\t\t\t"candidate_index": int(candidate_summary.get("candidate_index", -1)),
\t\t\t\t"issues": candidate_summary.get("issues", []).duplicate(true),
\t\t\t\t"solver_diagnostics": candidate_summary.get("solver_diagnostics", {}).duplicate(true)
\t\t\t})
\tresult.diagnostics["continuous_failure_count"] = result.diagnostics.continuous_failure_summary.size()

\tif selected_layout.is_empty():
\t\tvar continuous_failure := _join_issues([first_failure])
\t\tif not bool(options.get("allow_legacy_fallback", true)):
\t\t\tvar all_failures: Array[String] = []
\t\t\tfor failure: Dictionary in result.diagnostics.continuous_failure_summary:
\t\t\t\tall_failures.append(
\t\t\t\t\t"candidate %d: %s" % [
\t\t\t\t\t\tint(failure.get("candidate_index", -1)),
\t\t\t\t\t\t_join_issues(failure.get("issues", []))
\t\t\t\t\t]
\t\t\t\t)
\t\t\tresult.diagnostics["legacy_fallback"] = false
\t\t\tresult.diagnostics["continuous_failure_details"] = all_failures
\t\t\tresult.issues.append(
\t\t\t\t"Непрерывная композиция не смогла построить ни одного допустимого кандидата: %s" % _join_issues(all_failures)
\t\t\t)
\t\t\treturn result

\t\tvar legacy_result: Dictionary = LegacyComposerV2.compose(
\t\t\tdesign,
\t\t\tdemand,
\t\t\toptions
\t\t)
\t\tif bool(legacy_result.get("success", false)):
\t\t\tselected_layout = legacy_result.get("layout", {}).duplicate(true)
\t\t\tselected_layout["embedding_method"] = "legacy_orthogonal_fallback"
\t\t\tfloor_count = int(legacy_result.get("floor_count", 1))
\t\t\tresult.diagnostics["continuous_embedding"] = false
\t\t\tresult.diagnostics["legacy_fallback"] = true
\t\t\tresult.diagnostics["legacy_fallback_reason"] = continuous_failure
\t\t\tresult.diagnostics["legacy_diagnostics"] = legacy_result.get("diagnostics", {}).duplicate(true)
\t\telse:
\t\t\tresult.issues.append(
\t\t\t\t"Непрерывная композиция не прошла проверку (%s); совместимый ортогональный fallback также не сработал (%s)." % [
\t\t\t\t\tcontinuous_failure,
\t\t\t\t\t_join_issues(legacy_result.get("issues", []))
\t\t\t\t]
\t\t\t)
\t\t\treturn result
\telse:
\t\tresult.diagnostics["legacy_fallback"] = false
'''

    # V4: run continuous-only attempts first; the legacy layout is allowed only
    # after all V4 macro retries have been exhausted.
    old_v4_start = '''\tvar hinted_demand_result := _apply_aspect_sizing_hints(demand)
\tvar compose_demand: Dictionary = hinted_demand_result.demand
\tvar result: Dictionary = BaseComposer.compose_candidates(
\t\tdesign,
\t\tcompose_demand,
\t\toptions
\t)
\tvar aspect_hint_fallback := false
\tif not bool(result.get("success", false)) and bool(hinted_demand_result.changed):
\t\tresult = BaseComposer.compose_candidates(
\t\t\tdesign,
\t\t\tdemand,
\t\t\toptions
\t\t)
\t\taspect_hint_fallback = bool(result.get("success", false))
\tif not bool(result.get("success", false)):
\t\tvar retry_history: Array = options.get("_v4_macro_retry_history", [])
\t\tif not retry_history.is_empty():
\t\t\tresult.diagnostics["macro_layout_retry_count"] = retry_history.size()
\t\t\tresult.diagnostics["macro_layout_retry_failures"] = retry_history.duplicate(true)
\t\treturn result
'''
    new_v4_start = '''\tvar hinted_demand_result := _apply_aspect_sizing_hints(demand)
\tvar compose_demand: Dictionary = hinted_demand_result.demand
\tvar base_options := options.duplicate(true)
\tbase_options["allow_legacy_fallback"] = bool(options.get("_v4_allow_legacy_fallback", false))
\tvar result: Dictionary = BaseComposer.compose_candidates(
\t\tdesign,
\t\tcompose_demand,
\t\tbase_options
\t)
\tvar aspect_hint_fallback := false
\tif not bool(result.get("success", false)) and bool(hinted_demand_result.changed):
\t\tresult = BaseComposer.compose_candidates(
\t\t\tdesign,
\t\t\tdemand,
\t\t\tbase_options
\t\t)
\t\taspect_hint_fallback = bool(result.get("success", false))
\tif not bool(result.get("success", false)):
\t\treturn _retry_macro_layout_after_refinement_failure(
\t\t\tresult, design, demand, options, "macro_embedding"
\t\t)
'''

    old_retry = '''\tvar failed_layout: Dictionary = failed_result.get("layout", {})
\tvar failed_diagnostics: Dictionary = failed_result.get("diagnostics", {})
\tif (
\t\tstr(failed_layout.get("embedding_method", "")) != "continuous_force_layout"
\t\tor bool(failed_diagnostics.get("legacy_fallback", false))
\t):
\t\treturn failed_result

\tvar retry_index := int(options.get("_v4_macro_retry_index", 0))
\tvar retry_history: Array = options.get("_v4_macro_retry_history", []).duplicate(true)
\tretry_history.append(failure_context)
\tif retry_index >= MAX_MACRO_LAYOUT_RETRIES:
\t\tfailed_result.diagnostics["macro_layout_retry_count"] = maxi(0, retry_history.size() - 1)
\t\tfailed_result.diagnostics["macro_layout_retry_failures"] = retry_history
\t\treturn failed_result

\tvar retry_options := options.duplicate(true)
\tretry_options["_v4_macro_retry_index"] = retry_index + 1
\tretry_options["_v4_macro_retry_history"] = retry_history
\tretry_options["seed"] = int(options.get("seed", 0)) + (retry_index + 1) * 104729
\tvar retry_result: Dictionary = compose_candidates(
\t\tdesign, demand, retry_options
\t)
\tif bool(retry_result.get("success", false)):
\t\tretry_result.diagnostics["macro_layout_retry_count"] = retry_history.size()
\t\tretry_result.diagnostics["macro_layout_retry_failures"] = retry_history
\t\treturn retry_result
\tif not retry_result.diagnostics.has("macro_layout_retry_failures"):
\t\tretry_result.diagnostics["macro_layout_retry_count"] = retry_history.size()
\t\tretry_result.diagnostics["macro_layout_retry_failures"] = retry_history
\treturn retry_result
'''
    new_retry = '''\tvar failed_diagnostics: Dictionary = failed_result.get("diagnostics", {})
\t# A legacy layout is a terminal compatibility result. Never retry it as if
\t# it were a continuous embedding failure.
\tif bool(failed_diagnostics.get("legacy_fallback", false)):
\t\treturn failed_result

\tvar retry_index := int(options.get("_v4_macro_retry_index", 0))
\tvar retry_history: Array = options.get("_v4_macro_retry_history", []).duplicate(true)
\tretry_history.append({
\t\t"attempt": retry_index + 1,
\t\t"seed": int(options.get("seed", 0)),
\t\t"context": failure_context,
\t\t"issues": failed_result.get("issues", []).duplicate(true),
\t\t"candidate_count_tested": int(failed_diagnostics.get("candidate_count_tested", 0)),
\t\t"distinct_layouts": int(failed_diagnostics.get("distinct_layouts", 0)),
\t\t"continuous_failure_details": failed_diagnostics.get("continuous_failure_details", []).duplicate(true)
\t})
\tif retry_index >= MAX_MACRO_LAYOUT_RETRIES:
\t\tfailed_result.diagnostics["macro_layout_retry_count"] = retry_history.size() - 1
\t\tfailed_result.diagnostics["macro_layout_retry_failures"] = retry_history
\t\t# Keep existing playable compatibility, but only after all continuous
\t\t# attempts have failed. The result remains explicitly marked as legacy.
\t\tif not bool(options.get("_v4_allow_legacy_fallback", false)):
\t\t\tvar fallback_options := options.duplicate(true)
\t\t\tfallback_options["_v4_allow_legacy_fallback"] = true
\t\t\tfallback_options["_v4_macro_retry_history"] = retry_history
\t\t\tvar fallback_result: Dictionary = compose_candidates(
\t\t\t\tdesign, demand, fallback_options
\t\t\t)
\t\t\tif bool(fallback_result.get("success", false)):
\t\t\t\tfallback_result.diagnostics["macro_layout_retry_count"] = retry_history.size() - 1
\t\t\t\tfallback_result.diagnostics["macro_layout_retry_failures"] = retry_history
\t\t\t\tfallback_result.diagnostics["legacy_fallback_after_retries"] = true
\t\t\t\treturn fallback_result
\t\treturn failed_result

\tvar retry_options := options.duplicate(true)
\tretry_options["_v4_macro_retry_index"] = retry_index + 1
\tretry_options["_v4_macro_retry_history"] = retry_history
\tretry_options["seed"] = int(options.get("seed", 0)) + (retry_index + 1) * 104729
\tvar retry_result: Dictionary = compose_candidates(
\t\tdesign, demand, retry_options
\t)
\tif bool(retry_result.get("success", false)):
\t\tretry_result.diagnostics["macro_layout_retry_count"] = retry_history.size()
\t\tretry_result.diagnostics["macro_layout_retry_failures"] = retry_history
\t\treturn retry_result
\tif not retry_result.diagnostics.has("macro_layout_retry_failures"):
\t\tretry_result.diagnostics["macro_layout_retry_count"] = retry_history.size()
\t\tretry_result.diagnostics["macro_layout_retry_failures"] = retry_history
\treturn retry_result
'''

    # Regression: report fallback separately and fail the continuous regression
    # when any fixture only succeeds through the legacy orthogonal composer.
    old_test_head = '''\tvar passed := 0
\tvar failed := 0
\tvar skipped := 0
'''
    new_test_head = '''\tvar continuous_pass := 0
\tvar legacy_pass := 0
\tvar failed := 0
\tvar skipped := 0
'''
    old_test_fail = '''\t\tif not bool(result.get("success", false)):
\t\t\tfailed += 1
\t\t\tpush_error("[SPATIAL TEST][FAIL] %s: %s" % [scenario_path.get_file(), _issue_summary(result.get("issues", []))])
\t\t\tcontinue
'''
    new_test_fail = '''\t\tif not bool(result.get("success", false)):
\t\t\tfailed += 1
\t\t\tpush_error(
\t\t\t\t"[SPATIAL TEST][FAIL] %s: %s | diagnostics=%s" % [
\t\t\t\t\tscenario_path.get_file(),
\t\t\t\t\t_issue_summary(result.get("issues", [])),
\t\t\t\t\tJSON.stringify(result.get("diagnostics", {}))
\t\t\t\t]
\t\t\t)
\t\t\tcontinue
'''
    old_test_success = '''\t\tpassed += 1
\t\tprint(
\t\t\t"[SPATIAL TEST][PASS] %s | spaces=%d transitions=%d floors=%d embedding=%s fallback=%s retries=%d candidates=%d distinct=%d" % [
\t\t\t\tscenario_path.get_file(),
\t\t\t\tdesign.spaces.size(),
\t\t\t\tdesign.transitions.size(),
\t\t\t\tint(result.get("floor_count", 1)),
\t\t\t\tstr(layout.get("embedding_method", "unknown")),
\t\t\t\tstr(result.get("diagnostics", {}).get("legacy_fallback", false)),
\t\t\t\tint(result.get("diagnostics", {}).get("macro_layout_retry_count", 0)),
\t\t\t\tint(result.get("diagnostics", {}).get("candidate_count_tested", 0)),
\t\t\t\tint(result.get("diagnostics", {}).get("distinct_layouts", 0))
\t\t\t]
\t\t)
'''
    new_test_success = '''\t\tvar used_legacy := bool(result.get("diagnostics", {}).get("legacy_fallback", false))
\t\tif used_legacy:
\t\t\tlegacy_pass += 1
\t\telse:
\t\t\tcontinuous_pass += 1
\t\tvar status := "LEGACY PASS" if used_legacy else "PASS"
\t\tprint(
\t\t\t"[SPATIAL TEST][%s] %s | spaces=%d transitions=%d floors=%d embedding=%s retries=%d candidates=%d distinct=%d" % [
\t\t\t\tstatus,
\t\t\t\tscenario_path.get_file(),
\t\t\t\tdesign.spaces.size(),
\t\t\t\tdesign.transitions.size(),
\t\t\t\tint(result.get("floor_count", 1)),
\t\t\t\tstr(layout.get("embedding_method", "unknown")),
\t\t\t\tint(result.get("diagnostics", {}).get("macro_layout_retry_count", 0)),
\t\t\t\tint(result.get("diagnostics", {}).get("candidate_count_tested", 0)),
\t\t\t\tint(result.get("diagnostics", {}).get("distinct_layouts", 0))
\t\t\t]
\t\t)
'''
    old_shared_wall_pass = '''\tif bool(shared_wall_result.get("success", false)):
\t\tpassed += 1
'''
    new_shared_wall_pass = '''\tif bool(shared_wall_result.get("success", false)):
\t\tcontinuous_pass += 1
'''
    old_test_end = '''\tprint("[SPATIAL TEST] COMPLETE | passed=%d failed=%d skipped=%d total=%d" % [passed, failed, skipped, SCENARIOS.size() + 1])
\tget_tree().quit(1 if failed > 0 else 0)
'''
    new_test_end = '''\tprint(
\t\t"[SPATIAL TEST] COMPLETE | continuous_pass=%d legacy_pass=%d failed=%d skipped=%d total=%d" % [
\t\t\tcontinuous_pass, legacy_pass, failed, skipped, SCENARIOS.size() + 1
\t\t]
\t)
\t# This is specifically a continuous-composer regression. A legacy-only
\t# success is useful runtime fallback, but it is not a passing solver test.
\tget_tree().quit(1 if failed > 0 or legacy_pass > 0 else 0)
'''

    replacements = [
        (files["v3"], old_v3, new_v3, "V3 fallback contract"),
        (files["v4"], old_v4_start, new_v4_start, "V4 continuous retry entry"),
        (files["v4"], old_retry, new_retry, "V4 retry and terminal fallback"),
        (files["test"], old_test_head, new_test_head, "Regression counters"),
        (files["test"], old_test_fail, new_test_fail, "Regression failure diagnostics"),
        (files["test"], old_test_success, new_test_success, "Regression fallback classification"),
        (files["test"], old_shared_wall_pass, new_shared_wall_pass, "Shared-wall regression counter"),
        (files["test"], old_test_end, new_test_end, "Regression summary and exit code"),
    ]

    # Validate every anchor before writing anything, preventing half-applied edits.
    for path, old, _new, label in replacements:
        count = originals[next(k for k, p in files.items() if p == path)].count(old)
        if count != 1:
            print(f"Preflight failed: {label}: expected one anchor in {path.relative_to(ROOT)}, found {count}.")
            return 3

    for path in files.values():
        backup(path)

    try:
        for path, old, new, label in replacements:
            replace_once(path, old, new, label)
    except Exception:
        # Restore every source if any replacement unexpectedly fails.
        for key, path in files.items():
            path.write_text(originals[key], encoding="utf-8", newline="")
        raise

    print("Spatial composer fixes applied.")
    print("Backups: *.bak_spatialfix")
    print("Changed files:")
    for path in files.values():
        print(f"  {path.relative_to(ROOT)}")
    print("Run tests/continuous_spatial_composer_regression_test.tscn with F6 in Godot.")
    print("This script does not claim the GDScript was executed or compiled.")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        raise SystemExit(1)
