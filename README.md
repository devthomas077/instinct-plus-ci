# instinct-plus-ci

CI only. This repository holds the workflow files that build, test and photograph the app in
`devthomas077/instinct-plus-native`, which is private. Nothing else is here: no app source, no
assets, no keys, no room token.

Why it exists: GitHub Actions is free and unlimited on public repositories and metered on
private ones. Keeping only the workflows here keeps the code private and the runners free.

Each job checks the private repository out with a read-only deploy key (`CI_DEPLOY_KEY`), so a
run here builds exactly the code that is in the private repository.
