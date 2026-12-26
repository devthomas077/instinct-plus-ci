import pathlib, sys

# Five themes of our own, beside the seven that ship with the app. A theme is a palette, not a
# colour: each one carries a light scheme and a dark scheme that were chosen separately, because a
# single hue at two brightnesses reads as the same theme twice.
root = pathlib.Path(sys.argv[1])
base = root / "app/src/main/java/me/rerere/rikkahub/ui/theme"
out = base / "presets/OurThemes.kt"
if out.exists():
    print("patch-themes: %s already exists, skipping" % out.relative_to(root))
    sys.exit(0)

THEMES = [
    ("nile", "نيل", dict(
        lp="0xFF0E7490", lop="0xFFFFFFFF", lpc="0xFFCFF3FA", ls="0xFF3F6212", lbg="0xFFF7FCFD", lsf="0xFFFFFFFF", lsv="0xFFE6F4F7", lo="0xFF9DB6BC",
        dp="0xFF67E8F9", dop="0xFF062A33", dpc="0xFF0E4E5E", ds="0xFFBEF264", dbg="0xFF04141A", dsf="0xFF0A1E25", dsv="0xFF123039", do="0xFF3F6B75")),
    ("desert", "صحراء", dict(
        lp="0xFFB45309", lop="0xFFFFFFFF", lpc="0xFFFDEBD3", ls="0xFF7C2D12", lbg="0xFFFFFBF5", lsf="0xFFFFF8EE", lsv="0xFFF6EADB", lo="0xFFC9A98A",
        dp="0xFFFBBF24", dop="0xFF2A1A05", dpc="0xFF5A3B0B", ds="0xFFF97316", dbg="0xFF17100A", dsf="0xFF22180D", dsv="0xFF33240F", do="0xFF7A5B2E")),
    ("coral", "مرجان", dict(
        lp="0xFFE11D48", lop="0xFFFFFFFF", lpc="0xFFFFE4E9", ls="0xFF9F1239", lbg="0xFFFFF8F9", lsf="0xFFFFFFFF", lsv="0xFFFCE7EB", lo="0xFFD9A3AE",
        dp="0xFFFB7185", dop="0xFF2A0710", dpc="0xFF5C1023", ds="0xFFF0ABFC", dbg="0xFF170509", dsf="0xFF220A11", dsv="0xFF331017", do="0xFF7C3A47")),
    ("cairo-night", "ليل القاهرة", dict(
        lp="0xFF4338CA", lop="0xFFFFFFFF", lpc="0xFFE0E7FF", ls="0xFF1E40AF", lbg="0xFFF8F9FF", lsf="0xFFFFFFFF", lsv="0xFFE8EAF6", lo="0xFFA5A8C9",
        dp="0xFFA5B4FC", dop="0xFF0B1033", dpc="0xFF1E1B4B", ds="0xFF818CF8", dbg="0xFF05060F", dsf="0xFF0B0D1A", dsv="0xFF151930", do="0xFF3B3F6B")),
    ("glass", "زجاج", dict(
        lp="0xFF475569", lop="0xFFFFFFFF", lpc="0xFFE9EEF5", ls="0xFF334155", lbg="0xFFFBFCFE", lsf="0xFFFFFFFF", lsv="0xFFEDF1F6", lo="0xFFB8C2CE",
        dp="0xFFCBD5E1", dop="0xFF0F172A", dpc="0xFF1E293B", ds="0xFF94A3B8", dbg="0xFF0B1220", dsf="0xFF111A2B", dsv="0xFF1B2537", do="0xFF4A5A72")),
]

parts = ['''package me.rerere.rikkahub.ui.theme.presets

import androidx.compose.material3.Text
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.ui.graphics.Color
import me.rerere.rikkahub.ui.theme.PresetTheme

/**
 * The five themes I+ adds beside the seven the app ships with. Each has its own light and dark
 * palette; the names are the ones the reader sees, in the reader's language.
 */
''']

for tid, name, c in THEMES:
    fn = "".join(p.capitalize() for p in tid.split("-")) + "Preset"
    parts.append('''val %s by lazy {
    PresetTheme(
        id = "%s",
        name = { Text("%s") },
        standardLight = lightColorScheme(
            primary = Color(%s), onPrimary = Color(%s), primaryContainer = Color(%s),
            secondary = Color(%s), background = Color(%s), surface = Color(%s),
            surfaceVariant = Color(%s), outline = Color(%s),
        ),
        standardDark = darkColorScheme(
            primary = Color(%s), onPrimary = Color(%s), primaryContainer = Color(%s),
            secondary = Color(%s), background = Color(%s), surface = Color(%s),
            surfaceVariant = Color(%s), outline = Color(%s),
        ),
    )
}
''' % (fn, tid, name, c["lp"], c["lop"], c["lpc"], c["ls"], c["lbg"], c["lsf"], c["lsv"], c["lo"],
       c["dp"], c["dop"], c["dpc"], c["ds"], c["dbg"], c["dsf"], c["dsv"], c["do"]))

out.write_text("\n".join(parts), encoding="utf-8")
print("patch-themes: wrote %s (%d bytes, %d themes)" % (out.relative_to(root), out.stat().st_size, len(THEMES)))

# Register them. The list is the one place the picker reads, so a theme that is written but not
# listed is a file nobody can reach.
reg = base / "PresetTheme.kt"
src = reg.read_text(encoding="utf-8")
imports = "".join("import me.rerere.rikkahub.ui.theme.presets.%sPreset\n" % "".join(p.capitalize() for p in t[0].split("-")) for t in THEMES)
if "OurThemes" not in src:
    anchor = "import me.rerere.rikkahub.ui.theme.presets.MinimalThemePreset\n"
    if anchor not in src:
        print("patch-themes: the import anchor is gone, refusing to guess"); sys.exit(1)
    src = src.replace(anchor, anchor + imports, 1)
    anchor2 = "        ClaudeThemePreset,\n"
    if anchor2 not in src:
        print("patch-themes: the list anchor is gone, refusing to guess"); sys.exit(1)
    added = "".join("        %sPreset,\n" % "".join(p.capitalize() for p in t[0].split("-")) for t in THEMES)
    src = src.replace(anchor2, anchor2 + added, 1)
    reg.write_text(src, encoding="utf-8")
    print("patch-themes: registered %d themes in PresetThemes" % len(THEMES))
else:
    print("patch-themes: already registered")
