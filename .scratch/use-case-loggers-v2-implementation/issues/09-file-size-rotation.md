# 09: Implement strict size-based file rotation

**What to build:** FileRotation.size enforces strict whole-event UTF-8 byte caps end to end, rotating numbered backups, retaining bounded history, and reporting impossible oversized events without corrupting files.

**Blocked by:** 06

**Status:** claimed
**Labels:** ready-for-agent

- [ ] maxBytes and maxFiles validate as positive values.
- [ ] Rotation occurs before a write that would exceed the strict UTF-8 byte cap.
- [ ] Events are never split or byte-truncated across files.
- [ ] An event too large for an empty file is dropped and reported through onError.
- [ ] Size-only backups use numbered names and retain maxFiles backups plus the active file.
- [ ] append false truncates only the active file and does not delete backups.
- [ ] Rotation behavior remains correct across all implemented file formats.
