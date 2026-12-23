import pathlib, re, sys

# The debug screen is reachable: Settings -> About, long press. It draws sample messages, and
# those sample messages were Chinese. This translates the sample text only; no logic changes,
# and the long-press entry stays where it is.

root = pathlib.Path(sys.argv[1])
target = root / "app/src/main/java/me/rerere/rikkahub/ui/pages/debug/DebugVM.kt"
if not target.exists():
    raise SystemExit("patch-h: DebugVM.kt is not there: %s" % target)

PAIRS = [
    ('"这是一段很长的测试文本，用于测试 CursorWindow 的大小限制。"',
     '"A long test string, here to test the CursorWindow size limit."'),
    ('"Row too big to fit into CursorWindow 错误通常发生在单行数据超过 2MB 时。"',
     '"The Row too big to fit into CursorWindow error usually means one row is over 2MB."'),
    ('"快速"', '"Quick"'),
    ('"随机"', '"Random"'),
    ('"消息"', '"Message"'),
    ('"样例"', '"Sample"'),
    ('"用于"', '"For"'),
    ('"测试"', '"Test"'),
    ('"列表"', '"List"'),
    ('"渲染"', '"Render"'),
    ('"滚动"', '"Scroll"'),
    ('"性能"', '"Performance"'),
    ('"聊天"', '"Chat"'),
    ('"对话"', '"Conversation"'),
    ('"内容"', '"Content"'),
    ('"结构"', '"Structure"'),
    ('"验证"', '"Verify"'),
    ('"分页"', '"Paging"'),
    ('"顺序"', '"Order"'),
    ('"稳定"', '"Stable"'),
    ('"系统"', '"System"'),
    ('"用户"', '"User"'),
    ('"助手"', '"Assistant"'),
]

text = target.read_text(encoding="utf-8")
done = 0
for old, new in PAIRS:
    n = text.count(old)
    if n != 1:
        raise SystemExit("patch-h: expected 1 of %s in DebugVM.kt, found %d" % (old, n))
    text = text.replace(old, new)
    done += 1
target.write_text(text, encoding="utf-8")

CJK = re.compile(r'[\u4e00-\u9fff]')
left = [m.group(1) for m in re.finditer(r'"((?:[^"\\]|\\.)*)"', text) if CJK.search(m.group(1))]
print("patch-h: %d strings translated in DebugVM.kt" % done)
print("patch-h: CJK string literals left in DebugVM.kt: %d" % len(left))
if done != 23:
    raise SystemExit("patch-h: translated %d strings, expected 23" % done)
if left:
    raise SystemExit("patch-h: Chinese is still in DebugVM.kt: %s" % left)
print("patch-h: DebugVM.kt is clear")
