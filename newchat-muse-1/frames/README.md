# Frames

Nothing here is a picture. Every run publishes its own screenshots as the `walks-<job>` artifact,
and the run page prints each one with its hash and the commit that produced it:

    ::notice::FRAME 66-maqar-native.png md5=... commit=...

That line is the proof a frame belongs to the build it is shown with. A frame committed to the repo
is a picture of whatever build happened to be checked out when it was copied, and it looks exactly
like a fresh one: `frames/pixel5-api34/01-chat.png` was byte-identical across three different
commits while the run artifacts differed every time (13 Dec, main's note).

To look at a run's frames, open the run on GitHub, download the `walks-tonight-432` artifact, and
read the `screenshots/` folder in it. To name a specific picture in a message, use the artifact
path and the run id.
