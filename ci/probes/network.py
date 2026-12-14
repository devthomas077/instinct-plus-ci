#!/usr/bin/env python3
"""Break: a send is dropped instead of queued, so a message written offline never appears and never
goes out when the network returns. The network walk asserts both, so it has to go red.

The first version of this probe broke send(), which is the skin composers' path. The network walk
runs the classic composer, which calls sendStreaming(), so the probe broke code the walk never
touches and the walk stayed green for a reason that said nothing about the walk (run 48340719266).
"""
import sys
p = 'app/src/main/java/com/thomas0maged/relay/ChatViewModel.kt'
s = open(p, encoding='utf-8').read()
old = '''        _draft.value = ""
        lastSent = text
        _streamError.value = null
'''
new = '''        _draft.value = ""
        lastSent = text
        _streamError.value = null
        if (true) return
'''
if s.count(old) != 1:
    print('PROBE ANCHOR MISSING: sendStreaming() changed')
    sys.exit(2)
open(p, 'w', encoding='utf-8').write(s.replace(old, new))
print('PROBE APPLIED: a send through the classic composer is dropped instead of queued')
