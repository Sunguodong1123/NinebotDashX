"""Generate Android's theme catalogue and drawing dispatch from DashX's Swift registrations."""

import json
from pathlib import Path
import re


ANDROID_REGISTRY_PATH = Path(
    "android/app/src/main/kotlin/app/ninebot/dash/GeneratedDashboardThemeRegistry.kt"
)

# Android saves a theme's position in preferences. New themes must come after these.
PERSISTED_THEME_IDS = (
    "sport", "trackpro", "daylight", "bmwSport", "hyperdrive", "firefly",
    "blade", "kinetik", "virtualCockpit", "navHUD", "warpTunnel",
)
SEPARATE_RENDERER = "firefly"
SWIFT_CASE = re.compile(r'(\w+)(?:\s*=\s*"([A-Za-z][A-Za-z0-9_]*)")?')
SWIFT_STRING = r'"(?:[^"\\]|\\.)*"'
CONTINUOUS_DYNAMIC_PROPERTY = re.compile(r"^    var isContinuousDynamic: Bool \{ (?P<body>[^\n]+) \}$", re.M)


def _parse_catalogue(source: str) -> tuple[list[tuple[str, str]], dict[str, tuple[str, str]]]:
    declaration = re.search(r"^enum DashboardTheme\b[^{]*\{(?P<cases>.*?)\bvar id:", source, re.M | re.S)
    if declaration is None:
        raise ValueError("DashboardThemes.swift: could not find DashboardTheme cases")
    cases = []
    for line in declaration["cases"].splitlines():
        line = line.partition("//")[0].strip()
        if not line:
            continue
        if not line.startswith("case "):
            raise ValueError(f"DashboardThemes.swift: unsupported enum declaration {line!r}")
        for token in line.removeprefix("case ").split(","):
            item = SWIFT_CASE.fullmatch(token.strip())
            if item is None:
                raise ValueError(f"DashboardThemes.swift: invalid theme case {token!r}")
            name, identifier = item.groups()
            cases.append((name, identifier or name))

    names, ids = zip(*cases) if cases else ((), ())
    if len(set(names)) != len(names) or len(set(ids)) != len(ids):
        raise ValueError("DashboardThemes.swift: theme cases and IDs must be unique")
    if ids[: len(PERSISTED_THEME_IDS)] != PERSISTED_THEME_IDS:
        raise ValueError("DashboardThemes.swift: keep the persisted theme IDs in order and append new ones")

    label_pattern = rf"^\s*case \.(\w+):\s*return\s*\(({SWIFT_STRING}),\s*({SWIFT_STRING})\)"
    labels = {}
    for name, title, subtitle in re.findall(label_pattern, source, re.M):
        if name in labels:
            raise ValueError(f"DashboardThemes.swift: duplicate theme labels for {name}")
        labels[name] = (json.loads(title), json.loads(subtitle))
    if labels.keys() != set(names):
        raise ValueError("DashboardThemes.swift: every theme needs a title and subtitle")
    return cases, labels


def _parse_dispatch(source: str, names: set[str], *, name_of_source: str) -> dict[str, str]:
    entries = {}
    for name, function in re.findall(r"^\s*case \.(\w+):\s*(draw\w+Theme)\(", source, re.M):
        if name in entries:
            raise ValueError(f"{name_of_source}: duplicate drawing entry for {name}")
        entries[name] = function
    if entries.keys() != names:
        raise ValueError(f"{name_of_source}: register the drawing function for every vector theme")
    return entries


def _parse_continuous_dynamic(source: str, names: set[str]) -> list[str]:
    properties = list(CONTINUOUS_DYNAMIC_PROPERTY.finditer(source))
    if len(properties) != 1:
        raise ValueError("DashboardThemes.swift: expected one isContinuousDynamic property")
    body = properties[0]["body"]
    if body == "false":
        return []

    dynamic = []
    for token in body.split(" || "):
        match = re.fullmatch(r"self == \.(\w+)", token)
        if match is None or match[1] not in names:
            raise ValueError(f"DashboardThemes.swift: invalid animated theme reference {token!r}")
        if match[1] in dynamic:
            raise ValueError(f"DashboardThemes.swift: duplicate animated theme reference {token!r}")
        dynamic.append(match[1])
    return dynamic


def _kotlin_string(value: str) -> str:
    return json.dumps(value, ensure_ascii=False).replace("$", r"\$")


def _native_store_drawers(source_root: Path) -> tuple[dict[str, str], list[str]]:
    path = source_root / "DownloadedThemeRenderer.swift"
    if not path.is_file():
        return {}, []
    source = path.read_text(encoding="utf-8")
    declaration = re.search(r"^enum NativeStoreTheme\b[^\n]*\{\n    case ([a-z, ]+)\n", source, re.M)
    if declaration is None:
        return {}, []
    ids = [item.strip() for item in declaration[1].split(",")]
    if len(set(ids)) != len(ids) or any(not re.fullmatch(r"[a-z]+", item) for item in ids):
        raise ValueError(f"{path.name}: invalid store theme identifiers")
    names = set(ids)
    return _parse_dispatch(source, names, name_of_source=path.name), _parse_continuous_dynamic(source, names)


def render_registry(source_root: Path, available_drawers: set[str]) -> str:
    """Return the registry source for a given ios/NinebotDashX directory."""
    catalogue = (source_root / "DashboardThemes.swift").read_text(encoding="utf-8")
    cases, labels = _parse_catalogue(catalogue)
    names = {name for name, _ in cases}
    dynamic = _parse_continuous_dynamic(catalogue, names)
    dispatch = _parse_dispatch(
        (source_root / "NinebotThemes/NinebotThemeRenderer.swift").read_text(encoding="utf-8"),
        names - {SEPARATE_RENDERER},
        name_of_source="NinebotThemeRenderer.swift",
    )
    store_dispatch, store_dynamic = _native_store_drawers(source_root)
    if {identifier for _, identifier in cases} & store_dispatch.keys():
        raise ValueError("Store and built-in theme identifiers must be distinct")
    missing = (set(dispatch.values()) | set(store_dispatch.values())) - available_drawers
    if missing:
        raise ValueError(f"Missing generated Android draw functions: {', '.join(sorted(missing))}")
    lines = [
        "// Generated by tools/sync_themes.py from the Swift theme catalogue and renderer.",
        "",
        "package app.ninebot.dash",
        "",
        "import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySnapshot",
        "import com.zyfzsi.ninebotdash.renderer.DashCanvas",
        "import com.zyfzsi.ninebotdash.renderer.generated.*",
        "",
        "internal object GeneratedDashboardThemeRegistry {",
    ]
    # The two-column Android picker already uses the short Warp Tunnel caption.
    subtitles = [
        labels[name][1].partition(" · ")[0] if identifier == "warpTunnel" else labels[name][1]
        for name, identifier in cases
    ]
    for field, values in (
        ("ids", [identifier for _, identifier in cases]),
        ("names", [labels[name][0] for name, _ in cases]),
        ("subtitles", subtitles),
    ):
        lines.extend(["    @JvmField", f"    val {field} = arrayOf("])
        lines.extend(f"        {_kotlin_string(value)}," for value in values)
        lines.extend(["    )", ""])
    dynamic_ids = [_kotlin_string(identifier) for name, identifier in cases if name in dynamic]
    dynamic_ids.extend(_kotlin_string(identifier) for identifier in store_dynamic)
    lines.extend([
        "    @JvmStatic",
        "    fun isContinuousDynamic(theme: String): Boolean = when (theme) {",
    ])
    for identifier in dynamic_ids:
        lines.append(f"        {identifier} -> true")
    lines.extend([
        "        else -> false",
        "    }",
        "",
        "    fun draw(",
        "        theme: String,",
        "        canvas: DashCanvas,",
        "        powerFX: PowerFXState,",
        "        reactiveFX: ReactiveThemeState,",
        "        snapshot: TelemetrySnapshot",
        "    ) {",
        "        when (theme) {",
    ])
    for name, identifier in cases:
        if name in dispatch:
            lines.append(
                f"            {_kotlin_string(identifier)} -> {dispatch[name]}(canvas, powerFX, reactiveFX, snapshot)"
            )
    for identifier, function in store_dispatch.items():
        lines.append(f"            {_kotlin_string(identifier)} -> {function}(canvas, powerFX, reactiveFX, snapshot)")
    lines.extend(['            else -> error("未知仪表主题")', "        }", "    }", "}", ""])
    return "\n".join(lines)
