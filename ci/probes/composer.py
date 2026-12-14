#!/usr/bin/env python3
"""Break: the composer keeps only three characters of what is typed. The composer walk types a long
draft and asks for its token count and its slash list, so it has to go red."""
import sys
p = 'app/src/main/java/com/thomas0maged/relay/ChatViewModel.kt'
s = open(p, encoding='utf-8').read()
old = '    fun onDraft(value: String) {\n        _draft.value = value\n    }'
new = '    fun onDraft(value: String) {\n        _draft.value = value.take(3)\n    }'
if s.count(old) != 1:
    print('PROBE ANCHOR MISSING: onDraft changed')
    sys.exit(2)
open(p, 'w', encoding='utf-8').write(s.replace(old, new))
print('PROBE APPLIED: the composer keeps three characters')
