#!/usr/bin/env python3
"""Break: the settings screen draws nothing. The screens walk opens every screen, so the settings
one now comes up blank and the walk has to go red."""
import sys
p = 'app/src/main/java/com/thomas0maged/relay/ui/SettingsScreen.kt'
s = open(p, encoding='utf-8').read()
old = 'fun SettingsScreen(lang: String, onBack: () -> Unit, onLock: () -> Unit = {}) {\n'
new = old + '    if (true) return\n'
if s.count(old) != 1:
    print('PROBE ANCHOR MISSING: SettingsScreen signature changed')
    sys.exit(2)
open(p, 'w', encoding='utf-8').write(s.replace(old, new))
print('PROBE APPLIED: the settings screen draws nothing')
