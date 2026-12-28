#!/usr/bin/env python3
"""Static architecture, symbol-allowlist, SqlPlanOp bijection, and generic-bound
necessity gate for fluxionlab/axiom.

Checks performed (all fail-closed):
1. Whole-repository closed partition of `find src -name "moon.pkg"`:
   - 21 frozen v2 packages (root facade + 8 v2 subpkgs + 12 v2 internal pkgs)
     have zero tracked git diff and zero untracked files relative to 9cb5d759.
   - 3 shared infra packages (internal/kernel, internal/text, driver) match
     their fixed internal import manifests.
   - 2 new zero-FFI internal packages (internal/digest, internal/calendar) and
     4 new kernel public packages (ontology, plan, sql_compiler, engine) match
     their zero-v2 import allowlists and expose zero `@core.*` or leaked `@kernel.Cap`.
   - Leaf test-only comparison package (src/v2_comparison_test) has zero non-test
     source files and zero exported symbols.
   - Any unknown `src/**` subpackage is rejected.
2. Symbol-level `@core.*` allowlist on `src/driver/*.mbt` and `.mbti`:
   - Only `@core.DecimalValue` (and its `.unscaled`/`.scale`/constructors) is permitted.
3. Symbol-level `@text.*` allowlist and raw JSON ban on all new-kernel packages:
   - Prohibits `@json.parse`, `Json::stringify`, `.stringify(`.
   - Restricts `@text.*` to `{parse_json_strict, json_text, json_with_sorted_keys,
     JsonTextError, MAX_JSON_DEPTH, has_half_pair, without_half_pairs}`.
4. Bracket-balanced multiline generic bound 1-to-1 `.mbti` reconciliation and
   strict flip mutation check across existing `src/{ontology,plan,sql_compiler,engine}`:
   - Removing any public generic bound or unsealing any sealed `pub trait` must
     leave the package itself compiling cleanly while flipping >= 1 marked line
     in `scripts/must-not-compile/` from refused to compiled.
5. `SqlPlanOp` `.mbti` constructor 1-to-1 bijection check (when `src/sql_compiler` exists):
   - Verifies `|SqlPlanOp ctors| == |all_sql_plan_op_variants_sample| == |PlanOpTag|`
     with zero missing samples, zero wildcard arms, and zero tag collapses.

Pass `--self-test` to run built-in positive/negative discriminator self-tests.
"""

from __future__ import annotations

import collections
import os
import pathlib
import queue
import re
import shutil
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

ROOT = pathlib.Path(__file__).resolve().parent.parent
FROZEN_V2_BASELINE = "9cb5d75921cade5abcb8589732d8ccb174b2115a"
COPIES = 6

FROZEN_V2_SUBPKGS = (
    "src/core",
    "src/storage",
    "src/manifest",
    "src/runtime",
    "src/computations",
    "src/async_computations",
    "src/migration",
    "src/write_model_prototype",
)

FROZEN_V2_INTERNAL_PKGS = (
    "src/internal/committed",
    "src/internal/exact_int",
    "src/internal/joined",
    "src/internal/kept_events",
    "src/internal/manifest_json",
    "src/internal/own_schema",
    "src/internal/own_tables",
    "src/internal/secret_values",
    "src/internal/test_support",
    "src/internal/unclaimed_rows",
    "src/internal/unfinished_run",
    "src/internal/unfinished_work",
)

FROZEN_V2_ALL_PKGS = ("src",) + FROZEN_V2_SUBPKGS + FROZEN_V2_INTERNAL_PKGS

SHARED_INFRA_EXACT_INTERNAL_IMPORTS: dict[str, frozenset[str]] = {
    "src/internal/kernel": frozenset(),
    "src/internal/text": frozenset(),
    "src/driver": frozenset(
        {
            "fluxionlab/axiom/core",
            "fluxionlab/axiom/internal/kernel",
            "fluxionlab/axiom/internal/text",
        }
    ),
}

NEW_INTERNAL_ALLOWED_IMPORTS: dict[str, frozenset[str]] = {
    "src/internal/digest": frozenset(),
    "src/internal/calendar": frozenset({"fluxionlab/axiom/internal/text"}),
}

_NEW_SHARED = frozenset(
    {
        "fluxionlab/axiom/internal/kernel",
        "fluxionlab/axiom/internal/text",
        "fluxionlab/axiom/internal/digest",
        "fluxionlab/axiom/internal/calendar",
    }
)

NEW_PUBLIC_ALLOWED_IMPORTS: dict[str, frozenset[str]] = {
    "src/ontology": _NEW_SHARED,
    "src/plan": _NEW_SHARED | {"fluxionlab/axiom/ontology"},
    "src/sql_compiler": _NEW_SHARED
    | {"fluxionlab/axiom/ontology", "fluxionlab/axiom/plan"},
    "src/engine": _NEW_SHARED
    | {
        "fluxionlab/axiom/driver",
        "fluxionlab/axiom/ontology",
        "fluxionlab/axiom/plan",
        "fluxionlab/axiom/sql_compiler",
    },
}

NEW_PUBLIC_PKG_NAMES = ("ontology", "plan", "sql_compiler", "engine")
LEAF_COMPARISON_PKG = "src/v2_comparison_test"

ALLOWED_TEXT_SYMBOLS = frozenset(
    {
        "parse_json_strict",
        "json_text",
        "json_with_sorted_keys",
        "JsonTextError",
        "MAX_JSON_DEPTH",
        "has_half_pair",
        "without_half_pairs",
    }
)

ALLOWED_DRIVER_CORE_SYMBOLS = frozenset({"DecimalValue"})


def strip_comments_and_strings(source: str) -> str:
    """Replaces MoonBit comments and string/multiline-string literals with spaces
    while preserving line count and code identifiers."""
    out: list[str] = []
    i = 0
    n = len(source)
    while i < n:
        ch = source[i]
        # Line comment // ...
        if ch == "/" and i + 1 < n and source[i + 1] == "/":
            while i < n and source[i] != "\n":
                out.append(" ")
                i += 1
            continue
        # Multiline string / JS / raw literal line: #| ... or $| ...
        if ch in ("#", "$") and i + 1 < n and source[i + 1] == "|":
            while i < n and source[i] != "\n":
                out.append(" ")
                i += 1
            continue
        # Double-quoted string literal (optional b"..." prefix handled naturally)
        if ch == '"':
            out.append(" ")
            i += 1
            while i < n and source[i] != "\n":
                if source[i] == "\\" and i + 1 < n:
                    out.append("  ")
                    i += 2
                    continue
                if source[i] == '"':
                    out.append(" ")
                    i += 1
                    break
                out.append(" ")
                i += 1
            continue
        # Character literal '...'
        if ch == "'":
            out.append(" ")
            i += 1
            while i < n and source[i] != "\n":
                if source[i] == "\\" and i + 1 < n:
                    out.append("  ")
                    i += 2
                    continue
                if source[i] == "'":
                    out.append(" ")
                    i += 1
                    break
                out.append(" ")
                i += 1
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def parse_moon_pkg_import_entries(
    pkg_text: str,
) -> list[tuple[str, str | None, str | None]]:
    """Returns list of (pkg_path, alias_or_none, scope_or_none) from a moon.pkg file."""
    cleaned = re.sub(r"//[^\n]*", "", pkg_text)
    entries: list[tuple[str, str | None, str | None]] = []
    block_re = re.compile(r'import\s*\{([^}]*)\}(?:\s*for\s*"([^"]+)")?', re.S)
    entry_re = re.compile(r'"([^"]+)"(?:\s+(?:as\s+@?|@)([A-Za-z_][A-Za-z0-9_]*))?')
    for m in block_re.finditer(cleaned):
        body, scope = m.group(1), m.group(2)
        for em in entry_re.finditer(body):
            entries.append((em.group(1), em.group(2), scope))
    return entries


def parse_moon_pkg_imports(pkg_text: str) -> tuple[set[str], set[str]]:
    """Returns (non_test_axiom_imports, all_axiom_imports) from a moon.pkg file."""
    non_test: set[str] = set()
    all_imports: set[str] = set()
    for pkg_path, _, scope in parse_moon_pkg_import_entries(pkg_text):
        if pkg_path == "fluxionlab/axiom" or pkg_path.startswith("fluxionlab/axiom/"):
            all_imports.add(pkg_path)
            if scope not in ("test", "wbtest"):
                non_test.add(pkg_path)
    return non_test, all_imports


def aliases_for_pkg(pkg_text: str, target_pkg: str, default_alias: str) -> set[str]:
    """Returns all `@<name>` qualifier names that can refer to `target_pkg` in a package."""
    names = {default_alias}
    for pkg_path, alias, _ in parse_moon_pkg_import_entries(pkg_text):
        if pkg_path == target_pkg and alias:
            names.add(alias)
    return names


def git_run(args: list[str], cwd: pathlib.Path = ROOT) -> str:
    proc = subprocess.run(
        ["git", *args],
        cwd=str(cwd),
        capture_output=True,
        text=True,
        check=True,
    )
    return proc.stdout


def check_closed_package_partition_and_frozen_v2(root: pathlib.Path = ROOT) -> list[str]:
    errors: list[str] = []

    # 1. Discover every moon.pkg under src/
    found_pkgs = sorted(
        str(p.parent.relative_to(root)).replace("\\", "/")
        for p in (root / "src").rglob("moon.pkg")
        if "_build" not in p.parts
    )
    known_pkgs = (
        set(FROZEN_V2_ALL_PKGS)
        | set(SHARED_INFRA_EXACT_INTERNAL_IMPORTS)
        | set(NEW_INTERNAL_ALLOWED_IMPORTS)
        | set(NEW_PUBLIC_ALLOWED_IMPORTS)
        | {LEAF_COMPARISON_PKG}
    )

    for pkg in found_pkgs:
        if pkg not in known_pkgs:
            errors.append(f"UNKNOWN_SRC_PACKAGE:{pkg}")

    missing_frozen = [p for p in FROZEN_V2_ALL_PKGS if p not in found_pkgs]
    if missing_frozen:
        errors.append(f"MISSING_FROZEN_V2_PACKAGES:{missing_frozen}")

    # 2. Verify all 21 frozen v2 packages have zero tracked git diff & zero untracked files vs baseline
    root_frozen_specs = [
        "README.mbt.md",
        "src/moon.pkg",
        "src/pkg.generated.mbti",
        ":(glob)src/*.mbt",
    ]
    frozen_dir_specs = list(FROZEN_V2_SUBPKGS) + list(FROZEN_V2_INTERNAL_PKGS)
    all_frozen_specs = root_frozen_specs + frozen_dir_specs

    tracked_diff = [
        line.strip()
        for line in git_run(
            ["diff", "--name-only", FROZEN_V2_BASELINE, "--", *all_frozen_specs],
            cwd=root,
        ).splitlines()
        if line.strip()
    ]
    if tracked_diff:
        errors.append(
            f"FROZEN_V2_TRACKED_DIFF_VIOLATION:{len(tracked_diff)} files: {tracked_diff[:10]}"
        )

    untracked_frozen = [
        line.strip()
        for line in git_run(
            ["ls-files", "--others", "--exclude-standard", "--", *all_frozen_specs],
            cwd=root,
        ).splitlines()
        if line.strip()
    ]
    if untracked_frozen:
        errors.append(
            f"FROZEN_V2_UNTRACKED_FILE_VIOLATION:{len(untracked_frozen)} files: {untracked_frozen[:10]}"
        )

    # 3. Verify 3 shared infra packages fixed internal import sets
    for pkg, expected_set in SHARED_INFRA_EXACT_INTERNAL_IMPORTS.items():
        pkg_file = root / pkg / "moon.pkg"
        if not pkg_file.is_file():
            errors.append(f"MISSING_SHARED_PKG:{pkg}")
            continue
        _, all_imp = parse_moon_pkg_imports(pkg_file.read_text())
        if all_imp != expected_set:
            errors.append(
                f"SHARED_PKG_IMPORT_DRIFT:{pkg}: expected={sorted(expected_set)} actual={sorted(all_imp)}"
            )

    # 4. Verify new internal packages & new public packages import allowlists
    for pkg, allowed in list(NEW_INTERNAL_ALLOWED_IMPORTS.items()) + list(
        NEW_PUBLIC_ALLOWED_IMPORTS.items()
    ):
        pkg_file = root / pkg / "moon.pkg"
        if not pkg_file.is_file():
            continue
        _, all_imp = parse_moon_pkg_imports(pkg_file.read_text())
        disallowed = sorted(all_imp - allowed)
        if disallowed:
            errors.append(
                f"NEW_PKG_DISALLOWED_IMPORT:{pkg}: disallowed={disallowed} allowed={sorted(allowed)}"
            )

    # 5. Verify new public packages expose zero @core.* and zero leaked @kernel.Cap
    for pkg in NEW_PUBLIC_ALLOWED_IMPORTS:
        pkg_dir = root / pkg
        if not pkg_dir.is_dir():
            continue
        mbti = pkg_dir / "pkg.generated.mbti"
        if mbti.is_file():
            mbti_text = mbti.read_text()
            if "fluxionlab/axiom/core" in mbti_text or re.search(r"@core\.", mbti_text):
                errors.append(f"NEW_PUBLIC_MBTI_LEAKS_CORE:{pkg}")
            errors.extend(check_mbti_no_cap_leak(pkg, mbti_text))
        for mbt in sorted(pkg_dir.glob("*.mbt")):
            if mbt.name.endswith("test.mbt"):
                continue
            code = strip_comments_and_strings(mbt.read_text())
            if re.search(r"@core\.", code):
                errors.append(f"NEW_PUBLIC_SRC_REFERENCES_CORE:{mbt.relative_to(root)}")

    # 6. Verify leaf comparison test package when present
    leaf_dir = root / LEAF_COMPARISON_PKG
    if leaf_dir.is_dir():
        non_test_mbt = [
            f.name
            for f in sorted(leaf_dir.glob("*.mbt"))
            if not (f.name.endswith("_test.mbt") or f.name.endswith("_wbtest.mbt"))
        ]
        if non_test_mbt:
            errors.append(
                f"LEAF_COMPARISON_PKG_NON_TEST_SOURCES:{non_test_mbt}"
            )
        pkg_file = leaf_dir / "moon.pkg"
        if pkg_file.is_file():
            non_test_imp, _ = parse_moon_pkg_imports(pkg_file.read_text())
            if non_test_imp:
                errors.append(
                    f"LEAF_COMPARISON_PKG_NON_TEST_IMPORTS:{sorted(non_test_imp)}"
                )
        mbti = leaf_dir / "pkg.generated.mbti"
        if mbti.is_file():
            for line in mbti.read_text().splitlines():
                if line.startswith("pub "):
                    errors.append(f"LEAF_COMPARISON_PKG_EXPORTS_SYMBOL:{line}")

    return errors


def check_mbti_no_cap_leak(pkg: str, mbti_text: str) -> list[str]:
    """Ensures `@kernel.Cap` never leaks via return types, struct fields,
    enum/suberror constructors, `pub let` values, `pub type` aliases,
    callback parameter types, or `pub(open) trait` signatures."""
    errors: list[str] = []
    block_kind: str | None = None
    for lineno, line in enumerate(mbti_text.splitlines(), 1):
        stripped = line.strip()
        if stripped.startswith("pub(open) trait "):
            block_kind = "OPEN_TRAIT"
        elif stripped.startswith("pub(all) struct ") or stripped.startswith("pub struct "):
            block_kind = "FIELD"
        elif (
            stripped.startswith("pub(all) enum ")
            or stripped.startswith("pub enum ")
            or stripped.startswith("pub(all) suberror ")
            or stripped.startswith("pub suberror ")
        ):
            block_kind = "VARIANT"
        elif stripped == "}":
            block_kind = None

        if "@kernel.Cap" not in stripped:
            continue
        if block_kind == "OPEN_TRAIT":
            errors.append(f"MBTI_CAP_LEAK_OPEN_TRAIT:{pkg}:{lineno}:{stripped}")
        elif block_kind == "FIELD":
            errors.append(f"MBTI_CAP_LEAK_FIELD:{pkg}:{lineno}:{stripped}")
        elif block_kind == "VARIANT":
            errors.append(f"MBTI_CAP_LEAK_VARIANT:{pkg}:{lineno}:{stripped}")
        elif stripped.startswith("pub let ") or stripped.startswith("pub const "):
            errors.append(f"MBTI_CAP_LEAK_VALUE:{pkg}:{lineno}:{stripped}")
        elif stripped.startswith("pub type ") or stripped.startswith("pub typealias "):
            errors.append(f"MBTI_CAP_LEAK_TYPE:{pkg}:{lineno}:{stripped}")
        if "->" in stripped:
            rhs = stripped.split("->", 1)[1]
            if "@kernel.Cap" in rhs:
                errors.append(f"MBTI_CAP_LEAK_RETURN:{pkg}:{lineno}:{stripped}")
            lhs = stripped.split("->", 1)[0]
            # Check callback parameter like `((@kernel.Cap) -> ...)`
            if re.search(r"\([^()]*@kernel\.Cap[^()]*\)\s*->", lhs):
                errors.append(f"MBTI_CAP_LEAK_CALLBACK:{pkg}:{lineno}:{stripped}")
    return errors


def check_driver_core_symbol_allowlist_text(
    filename: str, text: str, core_aliases: set[str] | None = None
) -> list[str]:
    code = strip_comments_and_strings(text)
    aliases = core_aliases or {"core"}
    alias_pat = "|".join(re.escape(a) for a in sorted(aliases))
    errors: list[str] = []
    for m in re.finditer(rf"@(?:{alias_pat})\.([A-Za-z_][A-Za-z0-9_]*)", code):
        sym = m.group(1)
        if sym not in ALLOWED_DRIVER_CORE_SYMBOLS:
            errors.append(f"DISALLOWED_DRIVER_CORE_SYMBOL:{sym} ({filename})")
    return errors


def check_driver_core_symbol_allowlist(root: pathlib.Path = ROOT) -> list[str]:
    errors: list[str] = []
    driver_dir = root / "src" / "driver"
    pkg_file = driver_dir / "moon.pkg"
    core_aliases = (
        aliases_for_pkg(pkg_file.read_text(), "fluxionlab/axiom/core", "core")
        if pkg_file.is_file()
        else {"core"}
    )
    for path in sorted(driver_dir.glob("*.mbt")):
        errors.extend(
            check_driver_core_symbol_allowlist_text(
                str(path.relative_to(root)), path.read_text(), core_aliases
            )
        )
    mbti = driver_dir / "pkg.generated.mbti"
    if mbti.is_file():
        mbti_text = mbti.read_text()
        errors.extend(
            check_driver_core_symbol_allowlist_text(
                str(mbti.relative_to(root)), mbti_text, core_aliases
            )
        )
        errors.extend(check_mbti_no_cap_leak("src/driver", mbti_text))
    return errors


def check_new_kernel_text_json_allowlist_text(
    filename: str,
    text: str,
    text_aliases: set[str] | None = None,
    json_aliases: set[str] | None = None,
) -> list[str]:
    code = strip_comments_and_strings(text)
    t_aliases = text_aliases or {"text"}
    j_aliases = json_aliases or {"json"}
    t_pat = "|".join(re.escape(a) for a in sorted(t_aliases))
    j_pat = "|".join(re.escape(a) for a in sorted(j_aliases))
    errors: list[str] = []
    if re.search(rf"@(?:{j_pat})\.parse\b|Json::stringify\b|\.stringify\(", code):
        errors.append(f"FORBIDDEN_RAW_JSON_CALL:{filename}")
    for m in re.finditer(rf"@(?:{t_pat})\.([A-Za-z_][A-Za-z0-9_]*)", code):
        sym = m.group(1)
        if sym not in ALLOWED_TEXT_SYMBOLS:
            errors.append(f"DISALLOWED_TEXT_SYMBOL:{sym} ({filename})")
    return errors


def check_new_kernel_text_json_allowlist(root: pathlib.Path = ROOT) -> list[str]:
    errors: list[str] = []
    text_mbti = root / "src" / "internal" / "text" / "pkg.generated.mbti"
    if not text_mbti.is_file() or "pub fn parse_json_strict(" not in text_mbti.read_text():
        errors.append("MISSING_PARSE_JSON_STRICT_IN_TEXT_MBTI")

    target_dirs = [
        root / "src" / "internal" / "digest",
        root / "src" / "internal" / "calendar",
        root / "src" / "ontology",
        root / "src" / "plan",
        root / "src" / "sql_compiler",
        root / "src" / "engine",
    ]
    for d in target_dirs:
        if not d.is_dir():
            continue
        pkg_file = d / "moon.pkg"
        pkg_text = pkg_file.read_text() if pkg_file.is_file() else ""
        text_aliases = aliases_for_pkg(pkg_text, "fluxionlab/axiom/internal/text", "text")
        json_aliases = aliases_for_pkg(pkg_text, "moonbitlang/core/json", "json")
        for path in sorted(d.glob("*.mbt")):
            errors.extend(
                check_new_kernel_text_json_allowlist_text(
                    str(path.relative_to(root)),
                    path.read_text(),
                    text_aliases,
                    json_aliases,
                )
            )
    return errors


def find_matching_bracket(text: str, open_idx: int, open_ch: str = "[", close_ch: str = "]") -> int:
    depth = 0
    for i in range(open_idx, len(text)):
        c = text[i]
        if c == open_ch:
            depth += 1
        elif c == close_ch:
            depth -= 1
            if depth == 0:
                return i
    raise ValueError(f"Unbalanced {open_ch}...{close_ch} starting at offset {open_idx}")


def split_top_level_commas(text: str) -> list[tuple[int, int, str]]:
    """Splits `text` by commas at bracket depth 0, returning (start, end, segment)."""
    parts: list[tuple[int, int, str]] = []
    depth = 0
    start = 0
    for i, c in enumerate(text):
        if c in "[({":
            depth += 1
        elif c in "])}":
            depth -= 1
        elif c == "," and depth == 0:
            parts.append((start, i, text[start:i]))
            start = i + 1
    parts.append((start, len(text), text[start:]))
    return parts


def split_top_level_plus(text: str) -> list[tuple[int, int, str]]:
    """Splits a trait bound expression `A + B[X]` by `+` at bracket depth 0."""
    parts: list[tuple[int, int, str]] = []
    depth = 0
    start = 0
    for i, c in enumerate(text):
        if c in "[({":
            depth += 1
        elif c in "])}":
            depth -= 1
        elif c == "+" and depth == 0:
            parts.append((start, i, text[start:i]))
            start = i + 1
    parts.append((start, len(text), text[start:]))
    return parts


def normalize_bound_expr(bound: str) -> str:
    """Canonicalizes whitespace and package qualification for 1-to-1 .mbti comparison."""
    s = re.sub(r"\s+", "", bound)
    # Strip leading `@pkg.` qualifiers so source `Role` matches `.mbti` `@ontology.Role` or vice versa.
    s = re.sub(r"@[A-Za-z_][A-Za-z0-9_]*\.", "", s)
    return s


def extract_generic_bounds_from_text(
    text: str, *, include_mutations: bool = False
) -> tuple[list[tuple[str, str, str]], list[tuple[str, str]]]:
    """Bracket-balanced multiline parser for `pub (async )?fn[...]` generic bounds.

    Returns:
      - bounds_keys: list of (fn_name, type_param, normalized_bound)
      - mutations: list of (description, mutated_source_text) when include_mutations=True
    """
    cleaned = strip_comments_and_strings(text)
    bounds_keys: list[tuple[str, str, str]] = []
    mutations: list[tuple[str, str]] = []

    fn_header_re = re.compile(r"\bpub\s+(?:async\s+)?fn\s*\[")
    for m in fn_header_re.finditer(cleaned):
        open_idx = m.end() - 1
        close_idx = find_matching_bracket(cleaned, open_idx, "[", "]")
        after = cleaned[close_idx + 1 :]
        name_m = re.match(r"\s*([A-Za-z_][A-Za-z0-9_:]*(?:::[A-Za-z_][A-Za-z0-9_]*)?)\s*\(", after)
        if not name_m:
            continue
        fn_name = name_m.group(1)
        inner = text[open_idx + 1 : close_idx]
        for seg_s, seg_e, seg in split_top_level_commas(inner):
            stripped_seg = seg.strip()
            if not stripped_seg or ":" not in stripped_seg:
                continue
            colon_pos = seg.find(":")
            tp_raw = seg[:colon_pos].strip()
            if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", tp_raw):
                continue
            rhs_raw = seg[colon_pos + 1 :]
            plus_parts = [
                (ps, pe, p.strip())
                for ps, pe, p in split_top_level_plus(rhs_raw)
                if p.strip()
            ]
            for idx, (ps, pe, bound_str) in enumerate(plus_parts):
                norm_bound = normalize_bound_expr(bound_str)
                bounds_keys.append((fn_name, tp_raw, norm_bound))
                if include_mutations:
                    # Reconstruct generic param segment without this single bound.
                    remaining = [b for j, (_, _, b) in enumerate(plus_parts) if j != idx]
                    if remaining:
                        new_seg = f" {tp_raw} : {' + '.join(remaining)} "
                    else:
                        new_seg = f" {tp_raw} "
                    abs_s = open_idx + 1 + seg_s
                    abs_e = open_idx + 1 + seg_e
                    mutated = text[:abs_s] + new_seg + text[abs_e:]
                    mutations.append((f"{fn_name}[{tp_raw} : {norm_bound}]", mutated))

    return bounds_keys, mutations


def extract_sealed_traits_from_source(text: str) -> list[tuple[str, str]]:
    """Extracts non-open `pub trait <Name>` declarations and returns mutations that unseal them."""
    cleaned = strip_comments_and_strings(text)
    out: list[tuple[str, str]] = []
    for m in re.finditer(r"(?m)^([ \t]*)pub\s+trait\s+([A-Za-z_][A-Za-z0-9_]*)\b", cleaned):
        name = m.group(2)
        pub_idx = m.start() + len(m.group(1))
        mutated = text[:pub_idx] + "pub(open)" + text[pub_idx + 3 :]
        out.append((f"sealed trait {name}", mutated))
    return out


def parse_mbti_enum_ctors(mbti_text: str, enum_name: str) -> list[str] | None:
    m = re.search(
        rf"(?m)^pub(?:\(all\))?\s+enum\s+{re.escape(enum_name)}\s*\{{(.*?)^\}}",
        mbti_text,
        re.S,
    )
    if not m:
        return None
    ctors: list[str] = []
    for line in m.group(1).splitlines():
        s = line.strip()
        if not s or s.startswith("//"):
            continue
        cm = re.match(r"([A-Z][A-Za-z0-9_]*)\b", s)
        if cm:
            ctors.append(cm.group(1))
    return ctors


def check_sql_plan_op_bijection_texts(
    mbti_text: str, source_texts: list[str]
) -> list[str]:
    """Verifies 1-to-1 bijection between `SqlPlanOp` .mbti constructors,
    `all_sql_plan_op_variants_sample()`, and `SqlPlanOp::op_tag -> PlanOpTag`."""
    errors: list[str] = []
    ctors = parse_mbti_enum_ctors(mbti_text, "SqlPlanOp")
    tags = parse_mbti_enum_ctors(mbti_text, "PlanOpTag")
    if ctors is None:
        return ["MISSING_SQL_PLAN_OP_ENUM_IN_MBTI"]
    if tags is None:
        return ["MISSING_PLAN_OP_TAG_ENUM_IN_MBTI"]

    combined = "\n".join(strip_comments_and_strings(s) for s in source_texts)

    # 1. Extract constructors covered in all_sql_plan_op_variants_sample
    sample_m = re.search(
        r"\bfn\s+all_sql_plan_op_variants_sample\s*\([^)]*\)[^{]*\{", combined
    )
    if not sample_m:
        errors.append("MISSING_ALL_SQL_PLAN_OP_VARIANTS_SAMPLE_FN")
        return errors
    sample_end = find_matching_bracket(combined, sample_m.end() - 1, "{", "}")
    sample_body = combined[sample_m.end() : sample_end]
    sample_ctors = set(re.findall(r"\bSqlPlanOp::([A-Z][A-Za-z0-9_]*)\b", sample_body))
    if not sample_ctors:
        # Also allow unqualified constructor names inside the sample array
        sample_ctors = set(re.findall(r"\b([A-Z][A-Za-z0-9_]*)\b", sample_body)) & set(ctors)

    for c in ctors:
        if c not in sample_ctors:
            errors.append(f"MISSING_SAMPLE_FOR_CTOR:{c}")

    # 2. Parse SqlPlanOp::op_tag match arms and verify strict injectivity + zero wildcard
    tag_fn_m = re.search(r"\bfn\s+SqlPlanOp::op_tag\s*\([^)]*\)[^{]*\{", combined)
    if not tag_fn_m:
        errors.append("MISSING_SQL_PLAN_OP_TAG_FN")
        return errors
    tag_fn_end = find_matching_bracket(combined, tag_fn_m.end() - 1, "{", "}")
    tag_fn_body = combined[tag_fn_m.end() : tag_fn_end]
    if re.search(r"(?m)^\s*_\s*=>", tag_fn_body):
        errors.append("WILDCARD_ARM_FORBIDDEN_IN_OP_TAG")

    ctor_to_tag: dict[str, str] = {}
    tag_to_ctors: dict[str, list[str]] = collections.defaultdict(list)
    for arm_m in re.finditer(
        r"(?:SqlPlanOp::)?([A-Z][A-Za-z0-9_]*)\s*(?:\([^)]*\))?\s*=>\s*(?:PlanOpTag::)?([A-Z][A-Za-z0-9_]*)",
        tag_fn_body,
    ):
        c_name, t_name = arm_m.group(1), arm_m.group(2)
        if c_name in ctors:
            ctor_to_tag[c_name] = t_name
            tag_to_ctors[t_name].append(c_name)

    for c in ctors:
        if c not in ctor_to_tag:
            errors.append(f"MISSING_OP_TAG_ARM_FOR_CTOR:{c}")

    for t_name, mapped in sorted(tag_to_ctors.items()):
        if len(mapped) > 1:
            errors.append(f"NON_INJECTIVE_OP_TAG_COLLAPSE:{t_name}<-{mapped}")

    if len(set(ctors)) != len(set(tags)):
        errors.append(
            f"OP_TAG_CARDINALITY_MISMATCH:ctors={len(set(ctors))} tags={len(set(tags))}"
        )

    return errors


def check_sql_plan_op_bijection(root: pathlib.Path = ROOT) -> tuple[bool, list[str]]:
    mbti = root / "src" / "sql_compiler" / "pkg.generated.mbti"
    if not mbti.is_file():
        return False, []
    src_dir = root / "src" / "sql_compiler"
    sources = [
        p.read_text()
        for p in sorted(src_dir.glob("*.mbt"))
        if not p.name.endswith("test.mbt")
    ]
    return True, check_sql_plan_op_bijection_texts(mbti.read_text(), sources)


def collect_transitive_local_packages(
    root: pathlib.Path, active_pkgs: list[str]
) -> list[str]:
    """Computes the exact transitive closure of non-test local `fluxionlab/axiom/*`
    subpackages reachable from `active_pkgs`, `scripts/must-not-compile`, and
    `scripts/must-not-import`."""
    queue_rels: collections.deque[str] = collections.deque()
    seen: set[str] = set()

    def enqueue_rel(rel: str) -> None:
        rel = rel.strip("/")
        if rel and rel not in seen and (root / "src" / rel / "moon.pkg").is_file():
            seen.add(rel)
            queue_rels.append(rel)

    def enqueue_axiom_import(pkg_import: str) -> None:
        prefix = "fluxionlab/axiom/"
        if pkg_import.startswith(prefix):
            enqueue_rel(pkg_import[len(prefix) :])

    for pkg in active_pkgs:
        enqueue_rel(pkg)

    for script_mod in ("must-not-compile", "must-not-import"):
        mod_dir = root / "scripts" / script_mod
        if not mod_dir.is_dir():
            continue
        for pkg_file in sorted(mod_dir.rglob("moon.pkg")):
            if "_build" in pkg_file.parts:
                continue
            non_test, _ = parse_moon_pkg_imports(pkg_file.read_text())
            for imp in non_test:
                enqueue_axiom_import(imp)

    while queue_rels:
        rel = queue_rels.popleft()
        pkg_file = root / "src" / rel / "moon.pkg"
        if not pkg_file.is_file():
            continue
        non_test, _ = parse_moon_pkg_imports(pkg_file.read_text())
        for imp in non_test:
            enqueue_axiom_import(imp)

    return sorted(seen)


def copy_workspace_for_mutation(
    root: pathlib.Path, where: pathlib.Path, active_pkgs: list[str]
) -> None:
    where.mkdir(parents=True, exist_ok=True)
    shutil.copy(root / "moon.mod", where / "moon.mod")
    needed_src_dirs = collect_transitive_local_packages(root, active_pkgs)
    for rel in needed_src_dirs:
        src_p = root / "src" / rel
        if src_p.is_dir():
            shutil.copytree(
                src_p,
                where / "src" / rel,
                ignore=shutil.ignore_patterns("*test.mbt", "_build"),
                dirs_exist_ok=True,
            )
    (where / "scripts").mkdir(exist_ok=True)
    shutil.copy(
        root / "scripts" / "must-not-compile.sh",
        where / "scripts" / "must-not-compile.sh",
    )
    for mod in ("must-not-compile", "must-not-import"):
        shutil.copytree(
            root / "scripts" / mod,
            where / "scripts" / mod,
            ignore=shutil.ignore_patterns("_build"),
        )


def check_public_pkg_bounds_and_mutations(root: pathlib.Path = ROOT) -> tuple[int, int, list[str]]:
    active_pkgs = [
        name for name in NEW_PUBLIC_PKG_NAMES if (root / "src" / name / "moon.pkg").is_file()
    ]
    if not active_pkgs:
        return 0, 0, []

    errors: list[str] = []
    mutation_jobs: list[tuple[str, str, str, str, str]] = []
    total_bounds = 0

    for pkg_name in active_pkgs:
        pkg_dir = root / "src" / pkg_name
        mbti_path = pkg_dir / "pkg.generated.mbti"
        if not mbti_path.is_file():
            errors.append(f"MISSING_MBTI_FOR_PUBLIC_PKG:src/{pkg_name}")
            continue
        mbti_bounds, _ = extract_generic_bounds_from_text(mbti_path.read_text())
        src_bounds: list[tuple[str, str, str]] = []
        for mbt in sorted(pkg_dir.glob("*.mbt")):
            if mbt.name.endswith("test.mbt"):
                continue
            orig_text = mbt.read_text()
            b_keys, b_muts = extract_generic_bounds_from_text(
                orig_text, include_mutations=True
            )
            src_bounds.extend(b_keys)
            for desc, mutated in b_muts:
                mutation_jobs.append(
                    (pkg_name, mbt.name, f"src/{pkg_name}: {desc}", orig_text, mutated)
                )
            for desc, mutated in extract_sealed_traits_from_source(orig_text):
                mutation_jobs.append(
                    (pkg_name, mbt.name, f"src/{pkg_name}: {desc}", orig_text, mutated)
                )

        mbti_counter = collections.Counter(mbti_bounds)
        src_counter = collections.Counter(src_bounds)
        if mbti_counter != src_counter:
            missing_in_src = list((mbti_counter - src_counter).elements())
            extra_in_src = list((src_counter - mbti_counter).elements())
            errors.append(
                f"MBTI_BOUND_RECONCILIATION_MISMATCH:src/{pkg_name}: "
                f"in_mbti_only={missing_in_src} in_src_only={extra_in_src}"
            )
        total_bounds += len(mbti_bounds)

    if errors or not mutation_jobs:
        return len(active_pkgs), total_bounds, errors

    env = os.environ.copy()
    env["PATH"] = f"{pathlib.Path.home() / '.moon' / 'bin'}:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:" + env.get("PATH", "")

    with tempfile.TemporaryDirectory() as tmp:
        free: queue.Queue[pathlib.Path] = queue.Queue()
        workers = min(COPIES, len(mutation_jobs))
        for i in range(workers):
            wdir = pathlib.Path(tmp) / str(i)
            copy_workspace_for_mutation(root, wdir, active_pkgs)
            free.put(wdir)

        def run_mutation(job: tuple[str, str, str, str, str]) -> tuple[str, str | None]:
            pkg_name, filename, desc, orig_text, mutated_text = job
            where = free.get()
            target_file = where / "src" / pkg_name / filename
            try:
                target_file.write_text(mutated_text)
                # Strict criterion 1: package itself MUST still compile after removing bound / unsealing trait
                pkg_chk = subprocess.run(
                    ["moon", "check", "--target", "native", f"./src/{pkg_name}"],
                    cwd=str(where),
                    env=env,
                    capture_output=True,
                    text=True,
                )
                if pkg_chk.returncode != 0:
                    return (
                        desc,
                        f"MUTATED_PKG_FAILED_SELF_CHECK:{desc}:\n{pkg_chk.stdout}{pkg_chk.stderr}",
                    )
                # Strict criterion 2: >= 1 marked line in must-not-compile MUST flip to compiled (0 errors)
                mnc = subprocess.run(
                    ["bash", "scripts/must-not-compile.sh"],
                    cwd=str(where),
                    env=env,
                    capture_output=True,
                    text=True,
                )
                combined_out = mnc.stdout + mnc.stderr
                if mnc.returncode == 0:
                    return desc, f"REDUNDANT_BOUND_OR_SEAL_NO_LINE_FLIPPED:{desc}"
                if not re.search(r"expected \[[^\]]+\], the compiler said 0", combined_out):
                    return (
                        desc,
                        f"MUTATION_DID_NOT_FLIP_MARKED_LINE_TO_COMPILE:{desc}:\n{combined_out}",
                    )
                return desc, None
            finally:
                target_file.write_text(orig_text)
                free.put(where)

        with ThreadPoolExecutor(workers) as pool:
            for _, err in pool.map(run_mutation, mutation_jobs):
                if err is not None:
                    errors.append(err)

    return len(active_pkgs), total_bounds, errors


def run_self_test() -> int:
    # 1. Multiline nested generic bound parser + .mbti 1-to-1 reconciliation
    sample_src = """
///|
pub fn[
  E : EntityRole,
  R : PatchableRole[E] + WritableRole,
] apply_patch(
  x : E,
) -> Unit { () }

///|
pub trait PatchableRole {
  fn tag(Self) -> Int32
}
"""
    sample_mbti = """
pub fn[E : @ontology.EntityRole, R : @ontology.PatchableRole[E] + @ontology.WritableRole] apply_patch(E) -> Unit
"""
    src_b, src_m = extract_generic_bounds_from_text(sample_src, include_mutations=True)
    mbti_b, _ = extract_generic_bounds_from_text(sample_mbti)
    assert collections.Counter(src_b) == collections.Counter(mbti_b), (src_b, mbti_b)
    assert len(src_m) == 3, src_m
    sealed = extract_sealed_traits_from_source(sample_src)
    assert len(sealed) == 1 and "pub(open) trait PatchableRole" in sealed[0][1], sealed

    # 2. @text symbol-level allowlist & raw JSON ban (including import aliases)
    assert check_new_kernel_text_json_allowlist_text(
        "ok.mbt",
        "let j = @text.parse_json_strict(s)\nlet out = @text.json_text(@text.json_with_sorted_keys(j))",
    ) == []
    bad_text = check_new_kernel_text_json_allowlist_text(
        "bypass.mbt", "let xs = @text.json_texts_of_earlier_versions(s)"
    )
    assert any("DISALLOWED_TEXT_SYMBOL:json_texts_of_earlier_versions" in e for e in bad_text), bad_text
    bad_text_alias = check_new_kernel_text_json_allowlist_text(
        "alias_bypass.mbt",
        "let xs = @t_alias.parse_json(s)",
        text_aliases={"text", "t_alias"},
    )
    assert any("DISALLOWED_TEXT_SYMBOL:parse_json" in e for e in bad_text_alias), bad_text_alias
    bad_raw = check_new_kernel_text_json_allowlist_text(
        "raw.mbt", "let _ = @j_alias.parse(s)", json_aliases={"json", "j_alias"}
    )
    assert any("FORBIDDEN_RAW_JSON_CALL" in e for e in bad_raw), bad_raw

    # 2b. MoonBit 1.0 moon.pkg `@alias` and legacy `as @alias` import parsing
    alias_pkg_text = '''
import {
  "fluxionlab/axiom/internal/text" @t_modern,
  "moonbitlang/core/json" as @j_legacy,
}
'''
    parsed_aliases = parse_moon_pkg_import_entries(alias_pkg_text)
    assert ("fluxionlab/axiom/internal/text", "t_modern", None) in parsed_aliases, parsed_aliases
    assert ("moonbitlang/core/json", "j_legacy", None) in parsed_aliases, parsed_aliases
    assert "t_modern" in aliases_for_pkg(
        alias_pkg_text, "fluxionlab/axiom/internal/text", "text"
    )

    # 3. driver -> @core symbol-level allowlist (including import aliases) & Cap leak checks
    assert check_driver_core_symbol_allowlist_text(
        "ok.mbt", "let d = @core.DecimalValue::{ unscaled, scale }"
    ) == []
    bad_core = check_driver_core_symbol_allowlist_text(
        "leak.mbt",
        "let _ : @c_alias.Property? = None",
        core_aliases={"core", "c_alias"},
    )
    assert any("DISALLOWED_DRIVER_CORE_SYMBOL:Property" in e for e in bad_core), bad_core
    cap_leak_mbti = """
pub(all) enum BadEnum {
  Hold(@kernel.Cap)
}
pub let bad_cap : @kernel.Cap
pub type BadAlias = @kernel.Cap
"""
    cap_errs = check_mbti_no_cap_leak("src/test_pkg", cap_leak_mbti)
    assert any("MBTI_CAP_LEAK_VARIANT" in e for e in cap_errs), cap_errs
    assert any("MBTI_CAP_LEAK_VALUE" in e for e in cap_errs), cap_errs
    assert any("MBTI_CAP_LEAK_TYPE" in e for e in cap_errs), cap_errs

    # 4. SqlPlanOp 1-to-1 bijection
    good_mbti = """
pub(all) enum SqlPlanOp {
  InsertBorn(String)
  UpdateSet(String)
}
pub(all) enum PlanOpTag {
  InsertBornTag
  UpdateSetTag
}
"""
    good_src = """
pub fn all_sql_plan_op_variants_sample() -> Array[SqlPlanOp] {
  [SqlPlanOp::InsertBorn("a"), SqlPlanOp::UpdateSet("b")]
}
pub fn SqlPlanOp::op_tag(self : SqlPlanOp) -> PlanOpTag {
  match self {
    SqlPlanOp::InsertBorn(_) => PlanOpTag::InsertBornTag
    SqlPlanOp::UpdateSet(_) => PlanOpTag::UpdateSetTag
  }
}
"""
    assert check_sql_plan_op_bijection_texts(good_mbti, [good_src]) == []

    missing_sample_mbti = good_mbti.replace(
        "  UpdateSet(String)\n", "  UpdateSet(String)\n  NewOpHidden(String)\n"
    ).replace(
        "  UpdateSetTag\n", "  UpdateSetTag\n  NewOpHiddenTag\n"
    )
    miss_errs = check_sql_plan_op_bijection_texts(missing_sample_mbti, [good_src])
    assert any("MISSING_SAMPLE_FOR_CTOR:NewOpHidden" in e for e in miss_errs), miss_errs

    collapse_src = good_src.replace(
        "PlanOpTag::UpdateSetTag", "PlanOpTag::InsertBornTag"
    )
    coll_errs = check_sql_plan_op_bijection_texts(good_mbti, [collapse_src])
    assert any("NON_INJECTIVE_OP_TAG_COLLAPSE" in e for e in coll_errs), coll_errs

    # 5. End-to-end real temporary MoonBit workspace mutation positive + negative self-test
    #    (exercises transitive local closure including driver -> core -> internal/joined,
    #    moon check self-compile, and scripts/must-not-compile.sh strict line-flip detection).
    env = os.environ.copy()
    env["PATH"] = (
        f"{pathlib.Path.home() / '.moon' / 'bin'}:/opt/homebrew/opt/libpq/bin:/opt/homebrew/bin:"
        + env.get("PATH", "")
    )
    with tempfile.TemporaryDirectory() as tmp:
        syn_root = pathlib.Path(tmp) / "workspace"
        copy_workspace_for_mutation(ROOT, syn_root, [])
        # Verify transitive closure pulled in src/internal/joined via driver -> core
        assert (syn_root / "src" / "internal" / "joined" / "moon.pkg").is_file(), (
            "transitive closure missed src/internal/joined"
        )

        # Isolate synthetic workspace from any real new public packages and non-baseline
        # must-not-compile suites already present in ROOT.
        for pkg_name in NEW_PUBLIC_PKG_NAMES:
            shutil.rmtree(syn_root / "src" / pkg_name, ignore_errors=True)
        mnc_src_dir = syn_root / "scripts" / "must-not-compile" / "src"
        if mnc_src_dir.is_dir():
            for child in list(mnc_src_dir.iterdir()):
                if child.name != "refused":
                    if child.is_dir():
                        shutil.rmtree(child, ignore_errors=True)
                    else:
                        child.unlink(missing_ok=True)
            ref_dir = mnc_src_dir / "refused"
            if ref_dir.is_dir():
                for mbt_f in list(ref_dir.glob("*.mbt")):
                    if mbt_f.name != "driver_access.mbt":
                        mbt_f.unlink(missing_ok=True)

        # Create a synthetic src/ontology package with 1 sealed trait + 1 multiline generic bound
        onto_dir = syn_root / "src" / "ontology"
        onto_dir.mkdir(parents=True, exist_ok=True)
        (onto_dir / "moon.pkg").write_text(
            'import {\n  "fluxionlab/axiom/internal/kernel",\n}\n'
        )
        roles_base = """///|
pub trait SealedRole {
  fn role_tag(Self) -> Int32
}

///|
pub struct FactRole {}

///|
pub impl SealedRole for FactRole with fn role_tag(_self) {
  1
}

///|
pub fn[
  R : SealedRole,
] require_sealed_role(
  r : R,
) -> Int32 {
  let _ = r
  0
}
"""
        (onto_dir / "roles.mbt").write_text(roles_base)
        info_proc = subprocess.run(
            ["moon", "info", "./src/ontology"],
            cwd=str(syn_root),
            env=env,
            capture_output=True,
            text=True,
        )
        assert info_proc.returncode == 0, info_proc.stdout + info_proc.stderr

        # Extend synthetic scripts/must-not-compile with negative assertions for both constraints
        refused_dir = syn_root / "scripts" / "must-not-compile" / "src" / "refused"
        (refused_dir / "moon.pkg").write_text(
            'import {\n  "fluxionlab/axiom/driver",\n  "fluxionlab/axiom/ontology",\n  "moonbitlang/core/bigint",\n}\n\nsupported_targets = "native+js"\n'
        )
        (refused_dir / "ontology_probe.mbt").write_text(
            """///|
struct ForgedRole {}

///|
impl @ontology.SealedRole for ForgedRole with fn role_tag(_self) { //! 4099
  99
}

///|
fn cannot_pass_unsealed_int() -> Int32 {
  @ontology.require_sealed_role(0) //! 4059
}
"""
        )
        # Discover exact compiler error codes dynamically for the two probe lines so self-test
        # remains robust across moonc error code numbering while still asserting exact refusal.
        probe_chk = subprocess.run(
            ["moon", "check", "--target", "native", "--output-json"],
            cwd=str(syn_root / "scripts" / "must-not-compile"),
            env=env,
            capture_output=True,
            text=True,
        )
        import json as _json

        line_codes: dict[int, list[str]] = collections.defaultdict(list)
        for raw_line in (probe_chk.stdout + probe_chk.stderr).splitlines():
            try:
                diag = _json.loads(raw_line)
            except ValueError:
                continue
            if diag.get("level") == "error" and diag.get("path", "").endswith(
                "ontology_probe.mbt"
            ):
                lineno = int(diag["loc"].split(":")[0])
                line_codes[lineno].append(str(diag["error_code"]))
        assert 5 in line_codes and 11 in line_codes, (
            f"synthetic ontology_probe.mbt did not fail on expected lines: {dict(line_codes)}\n"
            f"{probe_chk.stdout}{probe_chk.stderr}"
        )
        c5 = " ".join(sorted(line_codes[5]))
        c11 = " ".join(sorted(line_codes[11]))
        (refused_dir / "ontology_probe.mbt").write_text(
            f"""///|
struct ForgedRole {{}}

///|
impl @ontology.SealedRole for ForgedRole with fn role_tag(_self) {{ //! {c5}
  99
}}

///|
fn cannot_pass_unsealed_int() -> Int32 {{
  @ontology.require_sealed_role(0) //! {c11}
}}
"""
        )

        # Positive E2E: both the generic bound and the sealed trait are necessary -> 0 errors
        pkgs_n, bounds_n, e2e_errs = check_public_pkg_bounds_and_mutations(syn_root)
        assert pkgs_n == 1 and bounds_n == 1 and e2e_errs == [], (
            f"positive E2E mutation self-test failed: pkgs={pkgs_n} bounds={bounds_n} errs={e2e_errs}"
        )

        # Negative E2E: add a redundant generic bound with no corresponding must-not-compile line
        (onto_dir / "roles.mbt").write_text(
            roles_base
            + """
///|
pub fn[
  R : SealedRole,
] redundant_bound_probe(
  r : R,
) -> Int32 {
  let _ = r
  1
}
"""
        )
        info_proc2 = subprocess.run(
            ["moon", "info", "./src/ontology"],
            cwd=str(syn_root),
            env=env,
            capture_output=True,
            text=True,
        )
        assert info_proc2.returncode == 0, info_proc2.stdout + info_proc2.stderr

        pkgs_n2, bounds_n2, e2e_errs2 = check_public_pkg_bounds_and_mutations(syn_root)
        assert pkgs_n2 == 1 and bounds_n2 == 2, (pkgs_n2, bounds_n2)
        assert any(
            "REDUNDANT_BOUND_OR_SEAL_NO_LINE_FLIPPED:src/ontology: redundant_bound_probe[R : SealedRole]"
            in e
            for e in e2e_errs2
        ), f"negative E2E failed to catch redundant bound: {e2e_errs2}"

    print(
        "SELF_TEST_PASS: multiline_bounds, text_allowlist, driver_core_allowlist, "
        "cap_leak_guard, sql_plan_op_bijection, e2e_workspace_mutation_pos_and_neg all verified"
    )
    return 0


def main() -> int:
    if "--self-test" in sys.argv[1:]:
        return run_self_test()

    errors: list[str] = []
    errors.extend(check_closed_package_partition_and_frozen_v2(ROOT))
    errors.extend(check_driver_core_symbol_allowlist(ROOT))
    errors.extend(check_new_kernel_text_json_allowlist(ROOT))

    bijection_active, bijection_errs = check_sql_plan_op_bijection(ROOT)
    errors.extend(bijection_errs)

    active_public_count, total_bounds, bound_errs = check_public_pkg_bounds_and_mutations(ROOT)
    errors.extend(bound_errs)

    if errors:
        for err in errors:
            print(f"ERROR: {err}", file=sys.stderr)
        return 1

    print(
        f"every-bound-is-needed OK: frozen_v2=21/21 zero-diff+zero-untracked, "
        f"shared_infra=3/3 locked, driver_core_allowlist=OK, text_json_allowlist=OK, "
        f"new_public_pkgs={active_public_count}, bounds_verified={total_bounds}, "
        f"sql_plan_op_bijection={'active(OK)' if bijection_active else 'deferred(src/sql_compiler not yet created)'}"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
