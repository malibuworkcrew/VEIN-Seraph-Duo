# Building a release

Update project.json, config/settings.json, README.md, RELEASE.md and CHANGELOG.md together. Refresh the approved file list in tests/files.json with python scripts/manifest.py after reviewing your changes. Keep private data, personal paths, tokens, saves and proprietary game files out of the tree. Review media licenses.

Run the test and packaging commands in README.md, test a clean install, upgrade and removal, and record the game build and observed results. Mark unverified changes as prereleases. Commit source, then push a matching vMAJOR.MINOR.PATCH tag. The workflow builds player files for future tags. The migration publisher handles the historical tag. Push new tags individually.

The player archive carries readable mod source. Where present, folders ending in .pakdir are packed on installation. Keep generated in-game files out of source control.
