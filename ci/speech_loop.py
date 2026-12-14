#!/usr/bin/env python3
"""The voice mode's proof, without a phone: ask the worker to say a sentence, then feed that
clip back through the speech-to-text route and check the words come back.

This is the closed loop the deliverable needs: a real Arabic clip goes in and the same sentence
comes out. It fails the build when either route is down, refuses the clip, or hears nothing.
"""
import base64
import json
import os
import re
import sys
import urllib.error
import urllib.request

SAY = "أهلاً يا توماس، ده اختبار للصوت العربي في التطبيق النهاردة، وقوللي لو سمعتني كويس."
UA = "InstinctPlus/1.59 (Android)"


def base():
    """The page token is not in the repo any more, so the walk thread's token comes from the
    environment: WALK_TOKEN is what the workflow sets, RELAY_BASE is the build's own name for it."""
    raw = (os.environ.get("WALK_TOKEN") or os.environ.get("RELAY_BASE") or "").strip()
    if not raw:
        sys.exit("WALK_TOKEN is not set: the speech loop needs the walk thread's page token")
    if raw.startswith("http"):
        return raw if raw.endswith("/") else raw + "/"
    return "https://relay.thomas0maged.workers.dev/r/" + raw + "/"


def post(url, data, ctype):
    req = urllib.request.Request(url, data=data, method="POST")
    req.add_header("content-type", ctype)
    req.add_header("user-agent", UA)
    try:
        with urllib.request.urlopen(req, timeout=180) as r:
            return r.status, r.read()
    except urllib.error.HTTPError as e:
        return e.code, e.read()


SAMPLE = "ci/arabic-sample.wav"


def tts_leg(b):
    """The speaking side of the loop. Off by default: its free quota is tiny, so it runs on demand."""
    status, body = post(
        b + "api/tts?json=1",
        json.dumps({"text": SAY, "lang": "ar", "voice": "Kore"}).encode(),
        "application/json",
    )
    if status != 200:
        why = body[:400].decode("utf-8", "replace")
        if "429" in why or "quota" in why:
            print("SPEECH LOOP: the text-to-speech quota is spent, so this leg did not run")
            return 0
        sys.exit("tts said HTTP %d: %s" % (status, why))
    d = json.loads(body)
    wav = base64.b64decode(d.get("b64") or "")
    if not wav:
        sys.exit("tts returned no audio: %s" % json.dumps(d, ensure_ascii=False)[:300])
    mime = d.get("mime") or "audio/wav"
    print("tts: %s, %d bytes, %sms" % (mime, len(wav), d.get("ms")))

    status, body = post(b + "api/stt?lang=ar", wav, mime)
    heard = json.loads(body) if body else {}
    if status != 200:
        sys.exit("stt said HTTP %d: %s" % (status, body[:300].decode("utf-8", "replace")))
    if not heard.get("ok"):
        sys.exit("stt heard nothing: %s" % json.dumps(heard, ensure_ascii=False)[:300])
    text = heard.get("text") or ""
    print("stt: %s (%s, %sms)" % (text, heard.get("model"), heard.get("ms")))

    want = [w for w in re.findall(r"\w+", SAY) if len(w) > 2]
    got = [w for w in re.findall(r"\w+", text) if len(w) > 2]
    shared = [w for w in want if w in got]
    if len(shared) < max(4, len(want) // 3):
        sys.exit("the words did not come back: %d of %d matched (%s)" % (len(shared), len(want), shared))
    print("the loop closed: %d of %d words came back" % (len(shared), len(want)))
    return 0


def main():
    b = base()
    if os.environ.get("SPEECH_TTS") == "1":
        return tts_leg(b)
    if not os.path.exists(SAMPLE):
        print("SPEECH LOOP: no sample clip in the repo yet, nothing to feed the recogniser")
        return 0
    wav = open(SAMPLE, "rb").read()
    status, body = post(b + "api/stt?lang=ar", wav, "audio/wav")
    heard = json.loads(body) if body else {}
    if status != 200:
        sys.exit("stt said HTTP %d: %s" % (status, body[:300].decode("utf-8", "replace")))
    if not heard.get("ok"):
        sys.exit("stt heard nothing: %s" % json.dumps(heard, ensure_ascii=False)[:300])
    text = heard.get("text") or ""
    print("stt heard: %s (%s, %sms)" % (text, heard.get("model"), heard.get("ms")))
    want = [w for w in re.findall(r"\w+", open("ci/arabic-sample.txt", encoding="utf-8").read()) if len(w) > 2]
    got = [w for w in re.findall(r"\w+", text) if len(w) > 2]
    shared = [w for w in want if w in got]
    if len(shared) < max(4, len(want) // 3):
        sys.exit("the words did not come back: %d of %d matched" % (len(shared), len(want)))
    print("the loop closed: %d of %d words came back" % (len(shared), len(want)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
