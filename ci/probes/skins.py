#!/usr/bin/env python3
"""Break: the MiniChat skin draws nothing, the way a skin pointed at a missing resource would.
The skins walk expects its header and its bubbles, so it has to go red."""
import sys
p = 'app/src/main/java/com/thomas0maged/relay/ui/skins/MiniChatSkin.kt'
s = open(p, encoding='utf-8').read()
old = '    val dark = isSystemInDarkTheme()\n    val bg = if (dark) MiniChat.DarkBg else MiniChat.LightBg'
new = '    if (true) return\n' + old
if s.count(old) != 1:
    print('PROBE ANCHOR MISSING: MiniChatSkinScreen body changed')
    sys.exit(2)
open(p, 'w', encoding='utf-8').write(s.replace(old, new))
print('PROBE APPLIED: the MiniChat skin draws nothing')
