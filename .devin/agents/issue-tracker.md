# Issue tracker: Local Markdown

## Locations

- One feature per directory: `.scratch/<feature>/`.
- One ticket per file: `issues/<NN>-<slug>.md`, numbered from 01.
- New feature specs live at `.scratch/<feature>/spec.md`.
- The existing logsmith v1 spec remains at `docs/spec-v1.md`.
- Existing planning tickets and their map remain under `.scratch/logsmith/`.
- Give implementation efforts their own feature directory so resolved planning tickets remain distinct from implementation tickets.

## Ticket workflow

- Record `Type:`, `Status:`, and `Blocked by:` near the top.
- Use `Status: open` for new tickets and `Blocked by: none` for no blockers.
- Identify dependencies by ticket number within the same feature. Use explicit paths for cross-feature dependencies.
- The frontier consists of open, unclaimed tickets whose blockers are all resolved. Select by number; independent tickets may run concurrently.
- Claim a ticket by saving `Status: claimed` before starting work.
- Append conversation under `## Comments`.
- Resolve by recording the outcome, verification evidence, and commit pointer under `## Answer`, then setting `Status: resolved`.
- When a feature has a `map.md`, append a gist and ticket link to its Decisions-so-far section on resolution.
- Local status updates close work; a PR is not required.

## Triage

Record triage roles in a separate `Labels:` line using `.devin/agents/triage-labels.md`.
Keep `Status:` for lifecycle state: open, claimed, resolved.
A triage label does not satisfy a blocking dependency.

## Skill operations

- Publish: create the spec or individual ticket at the locations above.
- Fetch: read the referenced file, or locate its number within the feature.
- Preserve existing ticket numbers and history.
