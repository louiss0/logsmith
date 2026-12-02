# 10: Implement time-based file rotation

**What to build:** FileRotation.time and FileRotation.sizeAndTime provide aligned and rolling time rotation end to end with UTC hybrid timestamp and sequence backup names, correct composition, and bounded retention.

**Blocked by:** 09

**Status:** claimed
**Labels:** ready-for-agent

- [ ] FileRotation.time supports positive periods and aligned or rolling mode.
- [ ] Aligned mode uses UTC epoch-aligned period boundaries; rolling anchors at active-file open and re-anchors after rotation.
- [ ] Rotation is checked only before writes and uses no background timer.
- [ ] Hybrid UTC timestamp and sequence backup names disambiguate repeated rotations.
- [ ] sizeAndTime checks time first and rotates when either limit requires it.
- [ ] Retention counts backups rather than the active file and removes oldest backups.
- [ ] Rotated files remain valid artifacts for every file format.
