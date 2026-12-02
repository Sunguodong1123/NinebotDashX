"""Swift-to-Kotlin translation for the pure canvas theme subset.

Adapted from zyfzsi/NinebotDash v1.6.0 (4ed3b90), Tools/sync_themes.py.
Original source: https://github.com/zyfzsi/NinebotDash/blob/v1.6.0/Tools/sync_themes.py
SPDX-License-Identifier: GPL-3.0-only
"""

from __future__ import annotations

import re
from pathlib import Path

PACKAGE_NAME = "com.zyfzsi.ninebotdash.renderer.generated"


ENUM_CASE_MAP = {
    "DashFontWeight": {"medium": "MEDIUM", "semibold": "SEMIBOLD", "bold": "BOLD", "heavy": "HEAVY"},
    "DashTextAlign": {"left": "LEFT", "center": "CENTER", "right": "RIGHT"},
    "DashLineCap": {"butt": "BUTT", "round": "ROUND", "square": "SQUARE"},
    "DashLineJoin": {"miter": "MITER", "round": "ROUND", "bevel": "BEVEL"},
    "PowerLevel": {
        "unavailable": "UNAVAILABLE", "idle": "IDLE", "regen": "REGEN",
        "eco": "ECO", "sport": "SPORT", "boost": "BOOST", "max": "MAX",
    },
    "TelemetrySource": {
        "demo": "DEMO",
        "gpsIMU": "GPS_IMU",
        "vehicleBLE": "VEHICLE_BLE",
        "externalController": "EXTERNAL_CONTROLLER",
    },
    "BatterySourceKind": {
        "none": "NONE",
        "demo": "DEMO",
        "vehicleBLE": "VEHICLE_BLE",
        "smartBMS": "SMART_BMS",
        "xiaohaBLE": "XIAOHA_BLE",
        "voltageEstimated": "VOLTAGE_ESTIMATED",
    },
    "NavigationStatus": {
        "idle": "IDLE",
        "planning": "PLANNING",
        "navigating": "NAVIGATING",
        "rerouting": "REROUTING",
        "arrived": "ARRIVED",
        "error": "ERROR",
    },
    "NavigationTravelMode": {
        "electrobike": "ELECTROBIKE",
        "bicycling": "BICYCLING",
    },
    "NavigationManeuver": {
        "straight": "STRAIGHT",
        "left": "LEFT",
        "right": "RIGHT",
        "slightLeft": "SLIGHT_LEFT",
        "slightRight": "SLIGHT_RIGHT",
        "sharpLeft": "SHARP_LEFT",
        "sharpRight": "SHARP_RIGHT",
        "uTurn": "U_TURN",
        "roundabout": "ROUNDABOUT",
        "arrive": "ARRIVE",
        "unknown": "UNKNOWN",
    },
    "KeepoutAnchor": {
        "none": "NONE",
        "topRight": "TOP_RIGHT",
        "topLeft": "TOP_LEFT",
        "bottomRight": "BOTTOM_RIGHT",
        "bottomLeft": "BOTTOM_LEFT",
    },
    "UpperLayoutPolicy": {
        "expandHeroWhenNoNav": "EXPAND_HERO_WHEN_NO_NAV",
        "swapUpperLeftWidget": "SWAP_UPPER_LEFT_WIDGET",
    },
    "NavFrameStyle": {
        "seamlessVignette": "SEAMLESS_VIGNETTE",
        "sportBezel": "SPORT_BEZEL",
    },
    "MetricKind": {
        "tripDistance": "TRIP_DISTANCE",
        "maxSpeed": "MAX_SPEED",
        "avgSpeed": "AVG_SPEED",
        "vehicleBattery": "VEHICLE_BATTERY",
        "batteryVoltage": "BATTERY_VOLTAGE",
        "vehicleRange": "VEHICLE_RANGE",
        "peakPower": "PEAK_POWER",
        "clock": "CLOCK",
        "rideDuration": "RIDE_DURATION",
        "sourceStatus": "SOURCE_STATUS",
        "compassHeading": "COMPASS_HEADING",
        "phoneBattery": "PHONE_BATTERY",
    },
}

TYPE_MAP = {
    "NinebotThemeCanvas": "DashCanvas",
    "NinebotThemeTelemetry": "TelemetrySnapshot",
    "NinebotThemeSpeedSource": "TelemetrySource",
    "NinebotThemeBatterySource": "BatterySourceKind",
    "Bool": "Boolean",
}

ENUM_CASE_MAP["NinebotThemeSpeedSource"] = ENUM_CASE_MAP["TelemetrySource"]
ENUM_CASE_MAP["NinebotThemeBatterySource"] = ENUM_CASE_MAP["BatterySourceKind"]

ARGUMENT_ENUM_TYPES = {
    "weight": "DashFontWeight",
    "align": "DashTextAlign",
    "cap": "DashLineCap",
    "join": "DashLineJoin",
}


def map_type(t: str) -> str:
    t = t.strip()
    if t.endswith("?"):
        return f"{map_type(t[:-1])}?"
    if t.startswith("[") and t.endswith("]"):
        return f"List<{map_type(t[1:-1])}>"
    return TYPE_MAP.get(t, t)


def qualify_enum_case(value: str, enum_type: str) -> str:
    case = re.fullmatch(r"\.([A-Za-z_][A-Za-z0-9_]*)", value.strip())
    if case and case[1] in ENUM_CASE_MAP.get(enum_type, {}):
        return f"{enum_type}{case[0]}"
    return value


def split_top_level(s: str, sep: str = ",") -> list[str]:
    parts: list[str] = []
    buf: list[str] = []
    depth_p = depth_b = depth_c = 0
    in_str = False
    i = 0
    while i < len(s):
        ch = s[i]
        if in_str:
            buf.append(ch)
            if ch == "\\" and i + 1 < len(s):
                i += 1
                buf.append(s[i])
            elif ch == '"':
                in_str = False
        else:
            if ch == '"':
                in_str = True
                buf.append(ch)
            elif ch == "(":
                depth_p += 1
                buf.append(ch)
            elif ch == ")":
                depth_p -= 1
                buf.append(ch)
            elif ch == "[":
                depth_b += 1
                buf.append(ch)
            elif ch == "]":
                depth_b -= 1
                buf.append(ch)
            elif ch == "{":
                depth_c += 1
                buf.append(ch)
            elif ch == "}":
                depth_c -= 1
                buf.append(ch)
            elif ch == sep and depth_p == 0 and depth_b == 0 and depth_c == 0:
                parts.append("".join(buf))
                buf = []
            else:
                buf.append(ch)
        i += 1
    tail = "".join(buf)
    if tail or parts:
        parts.append(tail)
    return parts


def find_matching_paren(s: str, open_idx: int) -> int:
    depth = 0
    in_str = False
    i = open_idx
    while i < len(s):
        ch = s[i]
        if in_str:
            if ch == "\\" and i + 1 < len(s):
                i += 1
            elif ch == '"':
                in_str = False
        else:
            if ch == '"':
                in_str = True
            elif ch == "(":
                depth += 1
            elif ch == ")":
                depth -= 1
                if depth == 0:
                    return i
        i += 1
    return -1


def convert_string_interpolations(expr: str) -> str:
    r"""Converts Swift `"foo \(bar) baz"` into Kotlin `"foo ${bar} baz"` cleanly."""
    out: list[str] = []
    i = 0
    in_str = False
    while i < len(expr):
        ch = expr[i]
        if not in_str:
            if ch == '"':
                in_str = True
            out.append(ch)
            i += 1
            continue
        if ch == "\\" and i + 1 < len(expr) and expr[i + 1] == "(":
            end = find_matching_paren(expr, i + 1)
            if end != -1:
                inner = convert_expr(expr[i + 2 : end])
                out.append("${" + inner + "}")
                i = end + 1
                continue
        if ch == "\\" and i + 1 < len(expr):
            out.append(ch)
            out.append(expr[i + 1])
            i += 2
            continue
        if ch == '"':
            in_str = False
        out.append(ch)
        i += 1
    return "".join(out)


def convert_ternaries(expr: str) -> str:
    """Converts Swift ternary `cond ? a : b` (at any nesting level) to Kotlin `if (cond) a else b`."""
    depth_p = depth_b = depth_c = 0
    in_str = False
    q_idx = -1
    i = 0
    while i < len(expr):
        ch = expr[i]
        if in_str:
            if ch == "\\" and i + 1 < len(expr):
                i += 1
            elif ch == '"':
                in_str = False
        else:
            if ch == '"':
                in_str = True
            elif ch == "(":
                depth_p += 1
            elif ch == ")":
                depth_p -= 1
            elif ch == "[":
                depth_b += 1
            elif ch == "]":
                depth_b -= 1
            elif ch == "{":
                depth_c += 1
            elif ch == "}":
                depth_c -= 1
            elif ch == "?" and depth_p == 0 and depth_b == 0 and depth_c == 0:
                prev_ch = expr[i - 1] if i > 0 else " "
                next_ch = expr[i + 1] if i + 1 < len(expr) else " "
                if prev_ch.isspace() and next_ch.isspace():
                    q_idx = i
                    break
        i += 1

    if q_idx == -1:
        return transform_inside_delimiters(expr, convert_ternaries)

    depth_p = depth_b = depth_c = 0
    nested_q = 0
    in_str = False
    c_idx = -1
    i = q_idx + 1
    while i < len(expr):
        ch = expr[i]
        if in_str:
            if ch == "\\" and i + 1 < len(expr):
                i += 1
            elif ch == '"':
                in_str = False
        else:
            if ch == '"':
                in_str = True
            elif ch == "(":
                depth_p += 1
            elif ch == ")":
                depth_p -= 1
            elif ch == "[":
                depth_b += 1
            elif ch == "]":
                depth_b -= 1
            elif ch == "{":
                depth_c += 1
            elif ch == "}":
                depth_c -= 1
            elif depth_p == 0 and depth_b == 0 and depth_c == 0:
                prev_ch = expr[i - 1] if i > 0 else " "
                next_ch = expr[i + 1] if i + 1 < len(expr) else " "
                if ch == "?" and prev_ch.isspace() and next_ch.isspace():
                    nested_q += 1
                elif ch == ":" and prev_ch.isspace() and next_ch.isspace():
                    if nested_q == 0:
                        c_idx = i
                        break
                    nested_q -= 1
        i += 1

    if c_idx == -1:
        return expr

    cond = convert_ternaries(expr[:q_idx].strip())
    then_branch = convert_ternaries(expr[q_idx + 1 : c_idx].strip())
    else_branch = convert_ternaries(expr[c_idx + 1 :].strip())
    return f"if ({cond}) {then_branch} else {else_branch}"


def transform_inside_delimiters(s: str, fn) -> str:
    out: list[str] = []
    i = 0
    in_str = False
    while i < len(s):
        ch = s[i]
        if in_str:
            out.append(ch)
            if ch == "\\" and i + 1 < len(s):
                i += 1
                out.append(s[i])
            elif ch == '"':
                in_str = False
            i += 1
            continue
        if ch == '"':
            in_str = True
            out.append(ch)
            i += 1
        elif ch == "(":
            end = find_matching_paren(s, i)
            if end != -1:
                inner = s[i + 1 : end]
                parts = split_top_level(inner, ",")
                new_parts = []
                for p in parts:
                    m = re.match(r"^(\s*[A-Za-z_][A-Za-z0-9_]*\s*(?::|=(?!=))\s*)(.*)$", p, re.S)
                    if m and not p.strip().startswith("if "):
                        new_parts.append(m.group(1) + fn(m.group(2)))
                    else:
                        new_parts.append(fn(p))
                out.append("(" + ",".join(new_parts) + ")")
                i = end + 1
            else:
                out.append(ch)
                i += 1
        else:
            out.append(ch)
            i += 1
    return "".join(out)


def convert_call_named_args_and_lists(expr: str) -> str:
    """Converts Swift `foo(a: x, b: y)` -> `foo(a = x, b = y)` and `[a, b]` -> `listOf(a, b)`."""
    out: list[str] = []
    i = 0
    in_str = False
    while i < len(expr):
        ch = expr[i]
        if in_str:
            out.append(ch)
            if ch == "\\" and i + 1 < len(expr):
                i += 1
                out.append(expr[i])
            elif ch == '"':
                in_str = False
            i += 1
            continue

        if ch == '"':
            in_str = True
            out.append(ch)
            i += 1
            continue

        if ch == "[":
            immediate_prev = "".join(out)[-1] if out else ""
            depth = 0
            k = i
            s_in = False
            while k < len(expr):
                c2 = expr[k]
                if s_in:
                    if c2 == "\\" and k + 1 < len(expr):
                        k += 1
                    elif c2 == '"':
                        s_in = False
                else:
                    if c2 == '"':
                        s_in = True
                    elif c2 == "[":
                        depth += 1
                    elif c2 == "]":
                        depth -= 1
                        if depth == 0:
                            break
                k += 1
            if k < len(expr) and depth == 0:
                inner = expr[i + 1 : k]
                is_index = immediate_prev.isalnum() or immediate_prev in (")", "]", "_")
                if is_index:
                    out.append("[" + convert_call_named_args_and_lists(inner) + "]")
                else:
                    stripped = inner.strip()
                    if stripped == "":
                        out.append("mutableListOf()")
                    else:
                        items = [convert_call_named_args_and_lists(x.strip()) for x in split_top_level(inner, ",")]
                        out.append("listOf(" + ", ".join(items) + ")")
                i = k + 1
                continue

        if ch == "(":
            end = find_matching_paren(expr, i)
            if end != -1:
                prev_non_ws = ""
                j = len(out) - 1
                while j >= 0 and out[j].isspace():
                    j -= 1
                if j >= 0:
                    prev_non_ws = out[j][-1]
                preceding = "".join(out).rstrip()
                is_ctrl = bool(re.search(r"\b(if|while|when)\s*$", preceding))
                is_call = (not is_ctrl) and (prev_non_ws.isalnum() or prev_non_ws in ("_", ")"))
                inner = expr[i + 1 : end]
                if is_call:
                    parts = split_top_level(inner, ",")
                    new_parts = []
                    for p in parts:
                        m = re.match(r"^(\s*)([A-Za-z_][A-Za-z0-9_]*)\s*:\s*(.*)$", p, re.S)
                        if m:
                            ws, label, val = m.group(1), m.group(2), m.group(3)
                            if enum_type := ARGUMENT_ENUM_TYPES.get(label):
                                val = qualify_enum_case(val, enum_type)
                            new_parts.append(f"{ws}{label} = {convert_call_named_args_and_lists(val)}")
                        else:
                            new_parts.append(convert_call_named_args_and_lists(p))
                    out.append("(" + ",".join(new_parts) + ")")
                else:
                    out.append("(" + convert_call_named_args_and_lists(inner) + ")")
                i = end + 1
                continue

        out.append(ch)
        i += 1
    return "".join(out)


def replace_identifiers_outside_strings(expr: str) -> str:
    """Applies safe token-level Swift -> Kotlin mappings outside string literals."""
    parts = re.split(r'("(?:\\.|[^"\\])*")', expr)
    for idx in range(0, len(parts), 2):
        seg = parts[idx]
        seg = seg.replace("??", "?:")
        seg = seg.replace("...", "..")
        seg = re.sub(r"\bnil\b", "null", seg)
        seg = re.sub(r"(?<![\w.])acos\s*\(", "kotlin.math.acos(", seg)
        for enum_name, cases in ENUM_CASE_MAP.items():
            for sw_case, kt_case in cases.items():
                seg = re.sub(rf"\b{enum_name}\.{sw_case}\b", f"{map_type(enum_name)}.{kt_case}", seg)
        seg = re.sub(r"\.clipOutKeepouts\b", ".clipOutNinebotKeepouts", seg)
        seg = re.sub(r"\.drawNavigation\(\s*in\s*=", ".drawNavigationViewport(bounds =", seg)
        seg = re.sub(r"\.showsNavigation\b", ".navigationActive", seg)
        seg = re.sub(r"\.rideDurationLabel\b", ".durationLabel", seg)
        seg = re.sub(r"\.powerPercentDisplay\b", ".powerDisplay", seg)
        seg = re.sub(r"\b(text|parts\.value|speedText|bat\.percentText|pctStr|pctText)\.count\b", r"\1.length", seg)
        seg = re.sub(r"\.count\b", ".size", seg)
        seg = re.sub(r"\.isEmpty\b", ".isEmpty()", seg)
        seg = re.sub(r"\.append\(", ".add(", seg)
        parts[idx] = seg
    return "".join(parts)


def convert_expr(expr: str) -> str:
    s = expr.strip()
    if not s:
        return s
    s = convert_string_interpolations(s)
    s = convert_ternaries(s)
    s = convert_call_named_args_and_lists(s)
    s = replace_identifiers_outside_strings(s)
    return s


def convert_params(param_str: str) -> str:
    if not param_str.strip():
        return ""
    out: list[str] = []
    for raw in split_top_level(param_str, ","):
        p = raw.strip()
        if not p:
            continue
        m = re.match(r"^(?:_\s+|[A-Za-z_][A-Za-z0-9_]*\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*:\s*([^=]+?)(?:\s*=\s*(.+))?$", p)
        if not m:
            raise ValueError(f"Unsupported Swift parameter syntax: {p!r}")
        name = m.group(1)
        kt_type = map_type(m.group(2))
        default_val = m.group(3)
        if default_val is not None:
            default_val = qualify_enum_case(default_val, kt_type)
            out.append(f"{name}: {kt_type} = {convert_expr(default_val)}")
        else:
            out.append(f"{name}: {kt_type}")
    return ", ".join(out)


def join_multiline_statements(lines: list[str]) -> list[tuple[str, str]]:
    """Joins balanced multi-line Swift statements/declarations while preserving leading indentation."""
    merged: list[tuple[str, str]] = []
    i = 0
    while i < len(lines):
        raw = lines[i]
        stripped = raw.strip()
        if not stripped or stripped.startswith("//"):
            merged.append((raw[: len(raw) - len(raw.lstrip())], stripped))
            i += 1
            continue

        indent = raw[: len(raw) - len(raw.lstrip())]
        acc = stripped

        def needs_more(text: str) -> bool:
            dp = db = 0
            in_s = False
            k = 0
            while k < len(text):
                c = text[k]
                if in_s:
                    if c == "\\" and k + 1 < len(text):
                        k += 1
                    elif c == '"':
                        in_s = False
                else:
                    if c == '"':
                        in_s = True
                    elif c == "/" and k + 1 < len(text) and text[k + 1] == "/":
                        break
                    elif c == "(":
                        dp += 1
                    elif c == ")":
                        dp -= 1
                    elif c == "[":
                        db += 1
                    elif c == "]":
                        db -= 1
                k += 1
            if dp > 0 or db > 0:
                return True
            t = text.rstrip()
            if t.endswith((" ?", " :", "&&", "||", "+", "-", "*", "/")):
                return True
            return False

        while True:
            if needs_more(acc) and i + 1 < len(lines):
                i += 1
                nxt = lines[i].strip()
                if nxt.startswith("//"):
                    continue
                acc = acc + " " + nxt
                continue
            if i + 1 < len(lines):
                nxt = lines[i + 1].strip()
                if nxt.startswith(("? ", ": ", "&& ", "|| ")):
                    i += 1
                    acc = acc + " " + nxt
                    continue
            break
        merged.append((indent, acc))
        i += 1
    return merged


def transpile_swift_theme(source: str, filename: str) -> str:
    lines = android_source_lines(source, filename)
    stmts = join_multiline_statements(lines)
    attribution = []
    if "\n// Modified for NinebotDashX on " in source:
        attribution = [
            line for line in source.splitlines() if line.startswith((
                "// Copyright", "// Licensed under", "// Modified for NinebotDashX on ",
                "// Upstream source: ", "// author: ", "// authorUrl: ",
            ))
        ]

    out: list[str] = [
        f"// AUTO-GENERATED by tools/sync_themes.py from {filename}",
        "// SPDX-License-Identifier: GPL-3.0-only",
        *attribution,
        "",
        f"package {PACKAGE_NAME}",
        "",
        "import com.zyfzsi.ninebotdash.core.battery.BatterySourceKind",
        "import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySnapshot",
        "import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySource",
        "import com.zyfzsi.ninebotdash.renderer.*",
        "",
    ]

    block_stack: list[str] = []
    if_let_counter = 0
    kotlin_reserved = {"val", "var", "fun", "object", "when", "in", "is", "as"}
    i = 0
    while i < len(stmts):
        indent, stmt = stmts[i]

        if not stmt:
            out.append("")
            i += 1
            continue

        if stmt == "import Foundation":
            i += 1
            continue
        if stmt.startswith("import "):
            raise ValueError(f"{filename}: unsupported theme import: {stmt}")
        if stmt.startswith("defer "):
            raise ValueError(f"{filename}: use a native Android declaration for Swift defer")

        if stmt.startswith("//"):
            out.append(f"{indent}{stmt}")
            i += 1
            continue

        m_struct = re.match(r"^(public|private|internal)?\s*struct\s+([A-Za-z_][A-Za-z0-9_]*)(?:\s*:[^{]+)?\s*\{$", stmt)
        if m_struct:
            vis = m_struct.group(1) or ""
            name = m_struct.group(2)
            kt_vis = "private " if vis == "private" else ""
            fields: list[str] = []
            computed: list[tuple[str, str]] = []
            i += 1
            while i < len(stmts):
                f_ind, f_stmt = stmts[i]
                if f_stmt == "}":
                    break
                if not f_stmt or f_stmt.startswith("//"):
                    i += 1
                    continue
                m_prop = re.match(r"^(?:public\s+)?(let|var)\s+([A-Za-z_][A-Za-z0-9_]*)\s*:\s*([^={]+?)(?:\s*=\s*(.+))?$", f_stmt)
                m_comp = re.match(r"^(?:public\s+)?var\s+([A-Za-z_][A-Za-z0-9_]*)\s*:\s*([^{]+?)\s*\{\s*(.+?)\s*\}$", f_stmt)
                if m_comp:
                    computed.append((f"val {m_comp.group(1)}: {map_type(m_comp.group(2))} get() = {convert_expr(m_comp.group(3))}", f_ind))
                elif m_prop:
                    kw = "val" if m_prop.group(1) == "let" else "var"
                    pname = m_prop.group(2)
                    ptype = map_type(m_prop.group(3))
                    pval = m_prop.group(4)
                    if pval is not None:
                        fields.append(f"    {kw} {pname}: {ptype} = {convert_expr(pval)}")
                    else:
                        fields.append(f"    {kw} {pname}: {ptype}")
                else:
                    raise ValueError(f"{filename}: Unsupported struct member: {f_stmt!r}")
                i += 1
            if computed:
                out.append(f"{indent}{kt_vis}data class {name}(")
                out.append(",\n".join(fields))
                out.append(f"{indent}) {{")
                for c_line, _ in computed:
                    out.append(f"{indent}    {c_line}")
                out.append(f"{indent}}}")
            else:
                out.append(f"{indent}{kt_vis}data class {name}(")
                out.append(",\n".join(fields))
                out.append(f"{indent})")
            i += 1
            continue

        m_class = re.match(r"^(public|private|internal)?\s*(?:final\s+)?class\s+([A-Za-z_][A-Za-z0-9_]*)\s*\{$", stmt)
        if m_class:
            vis = m_class.group(1) or ""
            name = m_class.group(2)
            kt_vis = "private " if vis == "private" else ""
            out.append(f"{indent}{kt_vis}class {name} {{")
            block_stack.append("class")
            i += 1
            continue

        if re.match(r"^(?:public\s+)?init\(\)\s*\{\s*\}$", stmt) and block_stack and block_stack[-1] == "class":
            i += 1
            continue

        m_enum = re.match(r"^(public|private|internal)?\s*enum\s+([A-Za-z_][A-Za-z0-9_]*)(?:\s*:[^{]+)?\s*\{$", stmt)
        if m_enum:
            vis = m_enum.group(1) or ""
            name = m_enum.group(2)
            kt_vis = "private " if vis == "private" else ""
            cases: list[str] = []
            body_lines: list[tuple[str, str]] = []
            i += 1
            depth = 1
            while i < len(stmts) and depth > 0:
                e_ind, e_stmt = stmts[i]
                if e_stmt == "}" and depth == 1:
                    break
                if depth == 1 and re.match(r"^case\s+([A-Za-z_][A-Za-z0-9_]*)$", e_stmt):
                    c_name = e_stmt.split()[1]
                    cases.append(ENUM_CASE_MAP.get(name, {}).get(c_name, c_name.upper()))
                else:
                    body_lines.append((e_ind, e_stmt))
                    depth += e_stmt.count("{") - e_stmt.count("}")
                i += 1
            out.append(f"{indent}{kt_vis}enum class {name} {{")
            if body_lines:
                out.append(f"{indent}    " + ", ".join(cases) + ";")
                j = 0
                while j < len(body_lines):
                    b_ind, b_stmt = body_lines[j]
                    m_var = re.match(r"^(?:public\s+)?var\s+([A-Za-z_][A-Za-z0-9_]*)\s*:\s*([^{]+?)\s*\{$", b_stmt)
                    if m_var:
                        out.append(f"{b_ind}val {m_var.group(1)}: {map_type(m_var.group(2))}")
                        out.append(f"{b_ind}    get() = when (this) {{")
                        j += 1
                        while j < len(body_lines):
                            s_ind, s_stmt = body_lines[j]
                            if s_stmt == "}":
                                if j + 1 < len(body_lines) and body_lines[j + 1][1] == "}":
                                    j += 1
                                break
                            m_case = re.match(r"^case\s+(.+?):\s*return\s+(.+)$", s_stmt)
                            if m_case:
                                lhs = replace_identifiers_outside_strings(m_case.group(1).strip())
                                rhs = convert_expr(m_case.group(2))
                                out.append(f"{b_ind}        {lhs} -> {rhs}")
                            j += 1
                        out.append(f"{b_ind}    }}")
                    j += 1
            else:
                out.append(f"{indent}    " + ", ".join(cases))
            out.append(f"{indent}}}")
            i += 1
            continue

        m_func = re.match(
            r"^(public|private|internal)?\s*func\s+([A-Za-z_][A-Za-z0-9_]*)\s*\((.*)\)\s*(?:->\s*([^{]+?))?\s*\{$",
            stmt,
        )
        if m_func:
            vis = m_func.group(1) or ""
            fname = m_func.group(2)
            params = convert_params(m_func.group(3))
            ret = m_func.group(4)
            kt_vis = "private " if vis == "private" else ""
            ret_sig = f": {map_type(ret)}" if ret else ""
            out.append(f"{indent}{kt_vis}fun {fname}({params}){ret_sig} {{")
            block_stack.append("other")
            i += 1
            continue

        m_sw = re.match(r"^switch\s+(.+?)\s*\{$", stmt)
        if m_sw:
            out.append(f"{indent}when ({convert_expr(m_sw.group(1))}) {{")
            block_stack.append("switch")
            i += 1
            continue

        if block_stack and block_stack[-1] == "switch":
            m_case = re.match(r"^case\s+(.+?):\s*(.+)$", stmt)
            if m_case:
                lhs = convert_expr(m_case.group(1))
                rhs = convert_expr(m_case.group(2))
                out.append(f"{indent}{lhs} -> {rhs}")
                i += 1
                continue
            m_def = re.match(r"^default:\s*(.+)$", stmt)
            if m_def:
                out.append(f"{indent}else -> {convert_expr(m_def.group(1))}")
                i += 1
                continue

        m_gl = re.match(r"^guard\s+let\s+([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.+?)\s+else\s*\{\s*(.+?)\s*\}$", stmt)
        if m_gl:
            out.append(f"{indent}val {m_gl.group(1)} = {convert_expr(m_gl.group(2))} ?: {convert_expr(m_gl.group(3))}")
            i += 1
            continue

        m_gl_m = re.match(r"^guard\s+let\s+([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.+?)\s+else\s*\{$", stmt)
        if m_gl_m:
            vname = m_gl_m.group(1)
            vexpr = convert_expr(m_gl_m.group(2))
            body_stmts: list[str] = []
            i += 1
            while i < len(stmts) and stmts[i][1] != "}":
                body_stmts.append(convert_expr(stmts[i][1]))
                i += 1
            if len(body_stmts) == 1:
                out.append(f"{indent}val {vname} = {vexpr} ?: {body_stmts[0]}")
            else:
                out.append(f"{indent}val {vname} = {vexpr} ?: run {{ " + "; ".join(body_stmts) + " }")
            i += 1
            continue

        m_g = re.match(r"^guard\s+(.+?)\s+else\s*\{\s*(.+?)\s*\}$", stmt)
        if m_g:
            out.append(f"{indent}if (!({convert_expr(m_g.group(1))})) {{ {convert_expr(m_g.group(2))} }}")
            i += 1
            continue

        m_ifl = re.match(r"^if\s+let\s+([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.+?)\s*\{$", stmt)
        if m_ifl:
            if_let_counter += 1
            tmp = f"_opt{if_let_counter}"
            vname = m_ifl.group(1)
            vexpr = convert_expr(m_ifl.group(2))
            out.append(f"{indent}val {tmp} = {vexpr}")
            out.append(f"{indent}if ({tmp} != null) {{")
            out.append(f"{indent}    val {vname} = {tmp}")
            block_stack.append("other")
            i += 1
            continue

        m_elif = re.match(r"^\}\s*else\s+if\s+(.+?)\s*\{$", stmt)
        if m_elif:
            out.append(f"{indent}}} else if ({convert_expr(m_elif.group(1))}) {{")
            i += 1
            continue

        if re.match(r"^\}\s*else\s*\{$", stmt):
            out.append(f"{indent}}} else {{")
            i += 1
            continue

        m_if = re.match(r"^if\s+(.+?)\s*\{$", stmt)
        if m_if:
            out.append(f"{indent}if ({convert_expr(m_if.group(1))}) {{")
            block_stack.append("other")
            i += 1
            continue

        m_wh = re.match(r"^while\s+(.+?)\s*\{$", stmt)
        if m_wh:
            out.append(f"{indent}while ({convert_expr(m_wh.group(1))}) {{")
            block_stack.append("other")
            i += 1
            continue

        m_for_u = re.match(r"^for\s+([A-Za-z_][A-Za-z0-9_]*)\s+in\s+(.+?)\.\.<(.+?)\s*\{$", stmt)
        if m_for_u:
            out.append(f"{indent}for ({m_for_u.group(1)} in {convert_expr(m_for_u.group(2))} until {convert_expr(m_for_u.group(3))}) {{")
            block_stack.append("other")
            i += 1
            continue

        m_for_i = re.match(r"^for\s+([A-Za-z_][A-Za-z0-9_]*)\s+in\s+(.+?)\.\.\.(.+?)\s*\{$", stmt)
        if m_for_i:
            out.append(f"{indent}for ({m_for_i.group(1)} in {convert_expr(m_for_i.group(2))}..{convert_expr(m_for_i.group(3))}) {{")
            block_stack.append("other")
            i += 1
            continue

        m_for_in = re.match(r"^for\s+([A-Za-z_][A-Za-z0-9_]*)\s+in\s+(.+?)\s*\{$", stmt)
        if m_for_in:
            vname = m_for_in.group(1)
            if vname in kotlin_reserved:
                raise ValueError(f"{filename}: Avoid Kotlin keyword {vname!r} as loop variable")
            out.append(f"{indent}for ({vname} in {convert_expr(m_for_in.group(2))}) {{")
            block_stack.append("other")
            i += 1
            continue

        if stmt == "}":
            if block_stack:
                block_stack.pop()
            out.append(f"{indent}}}")
            i += 1
            continue

        m_decl = re.match(
            r"^(?:(public|private)\s+)?(let|var)\s+([A-Za-z_][A-Za-z0-9_]*)(?:\s*:\s*([^=]+?))?(?:\s*=\s*(.+))?$",
            stmt,
        )
        if m_decl:
            vis = m_decl.group(1) or ""
            kw = "val" if m_decl.group(2) == "let" else "var"
            vname = m_decl.group(3)
            if vname in kotlin_reserved:
                raise ValueError(f"{filename}: Avoid Kotlin keyword {vname!r} as variable name")
            vtype = m_decl.group(4)
            vinit = m_decl.group(5)
            kt_vis = "private " if vis == "private" else ""
            if vtype is not None:
                kt_t = map_type(vtype)
                if vinit is not None and vinit.strip() == "[]" and kt_t.startswith("List<") and kt_t.endswith(">"):
                    elem_t = kt_t[5:-1]
                    out.append(f"{indent}{kt_vis}val {vname} = mutableListOf<{elem_t}>()")
                elif vinit is not None:
                    out.append(f"{indent}{kt_vis}{kw} {vname}: {kt_t} = {convert_expr(vinit)}")
                elif kt_t.endswith("?") and block_stack and block_stack[-1] == "class":
                    out.append(f"{indent}{kt_vis}{kw} {vname}: {kt_t} = null")
                else:
                    out.append(f"{indent}{kt_vis}{kw} {vname}: {kt_t}")
            else:
                out.append(f"{indent}{kt_vis}{kw} {vname} = {convert_expr(vinit or '')}")
            i += 1
            continue

        m_assign = re.match(r"^([A-Za-z_][A-Za-z0-9_.\[\]]*)\s*(\+=|-=|\*=|/=|=(?!=))\s*(.+)$", stmt)
        if m_assign:
            out.append(f"{indent}{m_assign.group(1)} {m_assign.group(2)} {convert_expr(m_assign.group(3))}")
            i += 1
            continue

        if stmt.startswith("return "):
            out.append(f"{indent}return {convert_expr(stmt[7:])}")
        elif stmt == "return":
            out.append(f"{indent}return")
        else:
            out.append(f"{indent}{convert_expr(stmt)}")
        i += 1

    return "\n".join(out).rstrip() + "\n"


def android_source_lines(source: str, filename: str) -> list[str]:
    """Omit Swift declarations supplied by the native Kotlin renderer."""
    lines = []
    native_start = None
    for index, line in enumerate(source.splitlines(), start=1):
        marker = line.strip()
        if marker == "// DASHX-ANDROID-NATIVE-BEGIN":
            if native_start is not None:
                raise ValueError(f"{filename}:{index}: nested Android native declaration")
            native_start = index
        elif marker == "// DASHX-ANDROID-NATIVE-END":
            if native_start is None:
                raise ValueError(f"{filename}:{index}: unmatched end of Android native declaration")
            native_start = None
        elif native_start is None:
            if marker == "// DASHX-ANDROID-WALLPAPER":
                indent = line[:len(line) - len(line.lstrip())]
                line = f"{indent}canvas.drawWallpaper()"
            lines.append(line)
    if native_start is not None:
        raise ValueError(f"{filename}:{native_start}: unclosed Android native declaration")
    return lines


def transpile_file(src: Path, src_root: Path) -> str:
    """Translate an input file, using a path relative to the project root in diagnostics."""
    name = src.resolve().relative_to(src_root.resolve()).as_posix()
    return transpile_swift_theme(src.read_text(encoding="utf-8"), name)
