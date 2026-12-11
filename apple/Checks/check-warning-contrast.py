#!/usr/bin/env python3
"""Guard informational warning ink on Career Finder's light and dark surfaces."""
from pathlib import Path
import re

root = Path(__file__).resolve().parents[2]
palette = (root / "apple/AhmadCareer/NativeCareerViews.swift").read_text()
views = (root / "apple/AhmadCareer/NativeApplicationsViews.swift").read_text()


def colors(name):
    match = re.search(rf"static let {name} = adaptive\(light: 0x([0-9A-Fa-f]{{6}}), dark: 0x([0-9A-Fa-f]{{6}})\)", palette)
    assert match, f"Missing adaptive {name} color"
    return match.groups()


def luminance(hex_color):
    values = [int(hex_color[index:index + 2], 16) / 255 for index in (0, 2, 4)]
    linear = [value / 12.92 if value <= 0.04045 else ((value + 0.055) / 1.055) ** 2.4 for value in values]
    return sum(component * weight for component, weight in zip(linear, (0.2126, 0.7152, 0.0722)))


warning = colors("warning")
for theme in (0, 1):
    for background in ("surface", "canvas"):
        light, dark = sorted((luminance(warning[theme]), luminance(colors(background)[theme])))
        ratio = (dark + 0.05) / (light + 0.05)
        assert ratio >= 4.5, f"{background} theme {theme} warning contrast {ratio:.2f}:1 is below 4.5:1"
        print(f"{background} theme {theme}: {ratio:.2f}:1")

assert views.count("foregroundStyle(NativeDesign.warning)") == 4, "All four application warning texts must use the adaptive ink"
assert ".foregroundStyle(.orange)" not in views, "Default orange must not return to application warning text"
