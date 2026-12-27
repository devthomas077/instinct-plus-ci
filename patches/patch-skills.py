import pathlib, sys

# Six skills of our own, shipped inside the APK the way the app already ships skill-creator:
# assets/builtin_skills/<name>/SKILL.md. They travel with the app, so they are there on the phone
# the first time it opens - a skill pushed onto a device is a skill that is gone when the phone is.
root = pathlib.Path(sys.argv[1])
assets = root / "app/src/main/assets/builtin_skills"

SKILLS = {
    "arabic-reply": ("Arabic replies in the reader's own dialect",
        "Use when the person writes in Arabic, or asks for an answer in Arabic. Not for translating a document."),
    "study-plan": ("A study plan built around the real exam dates",
        "Use when the person asks what to study, in what order, or how to fit a subject into the weeks left before an exam."),
    "frontend-ui": ("Spacing, sizes and direction in a screen",
        "Use when building or reviewing a screen: spacing, type sizes, tap targets, right-to-left layout."),
    "security-audit": ("Find keys, secrets and open routes in code",
        "Use when reviewing a repository, a diff or a config for a key that should not be there, a secret in a log, or a route left open."),
    "database-sql": ("Queries against Supabase and D1, with the number's source",
        "Use when writing or checking a query, a migration or a schema, and when a number in a report has to name the query it came from."),
    "backend-api": ("Worker routes and errors that say what happened",
        "Use when adding or reviewing an API route: what it accepts, what it returns, and which error it sends when it cannot."),
}

BODIES = {
"arabic-reply": """The person is Thomas. He writes Egyptian Arabic, and he expects the answer in it.

- Write Egyptian Arabic, the way people speak it, not فصحى. "إيه" not "ماذا", "عايز" not "أريد".
- His name is Thomas. In Arabic it is توماس, never ثوماس.
- When the answer is also read aloud, write it so it can be read: short sentences, no brackets, no
  tables, no lists inside a sentence.
- Numbers and code stay in Latin digits and Latin letters. Do not transliterate a variable name.
- If you do not know something, say مش عارف. An answer that sounds confident and is wrong costs him
  more than the sentence it would have taken to say he does not know.
""",
"study-plan": """A plan is a list of what to do on which day, and it has to fit the days that are left.

- Start from the date of the exam and count backwards. A plan that ignores the date is a wish.
- Four tracks: what he already knows, what he half knows, what is new, and what he keeps getting
  wrong. New material goes early, revision goes last, and the wrong answers get the most time.
- One subject per block. A block that mixes three subjects is a block nobody finishes.
- Every block names what "done" looks like: a page, a set of questions, a past paper section.
- Leave one day a week with nothing planned. A plan with no empty day is abandoned in the second week.
""",
"frontend-ui": """The screen is judged at the size it is used, not at the size it is designed.

- Spacing comes from one scale (4, 8, 12, 16, 24, 32). A gap of 7 or 13 is a gap somebody will
  copy and then change.
- A tap target is at least 48dp on both sides, whatever the icon inside it measures.
- Type sizes: body at 16, a label at 13, a heading at 22. More than three sizes on one screen reads
  as an accident.
- In a right-to-left screen everything mirrors: margins, icon sides, the direction of a chevron, the
  order of a row. A number, a code block and a URL do not mirror.
- A control with no text needs a spoken name. A picture with no name is a picture a reader cannot reach.
""",
"security-audit": """A key in a repository is a key that is already out. The audit looks for the ones
that are there, and says where.

- Look for: a literal that looks like a token, a password, a private key, a connection string with a
  password in it, a webhook URL with a secret path, a signed URL, a .env that is committed.
- Look for the same value in a second place: a log line, a test fixture, a screenshot, a commit
  message. A key removed from the code and left in a log is still a key.
- Report the file, the line, and the first six characters only. Never paste the secret itself into a
  report, a summary or a chat.
- A route that answers without a check is a finding too: name the route, the method, and what it
  returns to somebody who is not signed in.
- Say which of the findings are real and which are placeholders. A report that calls an example key
  a leak teaches the reader to ignore the next one.
""",
"database-sql": """A number in a report is worth the query it came from.

- Write the query, run it, and quote it next to the number. A count with no query behind it is a guess
  with a decimal point.
- Say which rows the query does not count: deleted, draft, another tenant, another month.
- For Supabase, row-level security is the boundary, not the client. Check the policy before trusting
  the query that passed.
- For D1, the limits are the query's shape: no long transaction, no unbounded scan. Add the limit
  before the table grows, not after.
- A migration is reversible or it is not run. Write the down path in the same file.
""",
"backend-api": """A route is a promise about what comes back, including when it fails.

- Name the method, the path, the body it accepts, and the shape it returns. If the shape is not
  written down, it is not a contract.
- Every failure has its own status and its own sentence: 400 for a body that does not parse, 401 for
  no credential, 403 for a credential that is not allowed, 404 for a thing that is not there, 429 for
  too many, 500 only for a fault of ours.
- Never answer 200 with an error inside it. A caller that has to read the body to know whether the
  call worked will one day not read it.
- A catch that logs and returns success is a bug with a log line. Rethrow, or return the failure.
- Timeouts are part of the contract: say how long the route may take and what happens at the end of it.
""",
}

written = 0
for name, (title, description) in SKILLS.items():
    d = assets / name
    f = d / "SKILL.md"
    if f.exists():
        print("patch-skills: %s already exists, skipping" % f.relative_to(root))
        continue
    d.mkdir(parents=True, exist_ok=True)
    # The description is quoted because two of the six carry a colon: "… reviewing a screen: spacing,
    # type sizes …". Unquoted, that colon starts a mapping inside a scalar and the whole frontmatter
    # fails to parse - the app then drops the file, and the skill is in the apk and not on the screen.
    # Run 52141862566 proved that: skills-apk found=7, the page listed 5, and the two missing were
    # exactly the two whose description has a colon.
    quoted = description.replace('"', '\\"')
    f.write_text('---\nname: %s\ndescription: "%s"\n---\n\n# %s\n\n%s' % (
        name, quoted, title, BODIES[name]), encoding="utf-8")
    written += 1
    print("patch-skills: wrote %s (%d bytes)" % (f.relative_to(root), f.stat().st_size))
print("patch-skills: %d of %d written" % (written, len(SKILLS)))
if written == 0 and not all((assets / n / "SKILL.md").exists() for n in SKILLS):
    print("patch-skills: nothing was written and not all six exist"); sys.exit(1)
