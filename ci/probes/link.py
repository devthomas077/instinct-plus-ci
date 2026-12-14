#!/usr/bin/env python3
"""Break: the link gate always passes, so the app opens the chat with no link saved at all.
The link walk asserts the opposite, so it has to go red on this."""
import sys
p = 'app/src/main/java/com/thomas0maged/relay/MainActivity.kt'
s = open(p, encoding='utf-8').read()
old = 'var linkSet by remember { mutableStateOf(com.thomas0maged.relay.data.RelayLink.isSet(this)) }'
new = 'var linkSet by remember { mutableStateOf(true) }'
if s.count(old) != 1:
    print('PROBE ANCHOR MISSING: the link gate line is not in MainActivity.kt any more')
    sys.exit(2)
open(p, 'w', encoding='utf-8').write(s.replace(old, new))
print('PROBE APPLIED: the link gate always passes')
