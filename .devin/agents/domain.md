# Domain docs

## Layout and reading rules

This repo uses a single context. All paths are relative to the repository root.

Before exploring domain code:
- Read root `GLOSSARY.md`.
- Read relevant decisions under `docs/adr/`.

If either location is absent, proceed silently. Create domain documents lazily through domain-modeling when terms or decisions are resolved.

## Vocabulary

Use glossary terms in code, tickets, tests, and proposals.
Respect explicitly avoided synonyms.
If a needed concept is missing, reconsider the term or note the gap for domain-modeling.

## Decision conflicts

Explicitly flag proposals that contradict an existing ADR, identify the ADR, and explain why reopening the decision is warranted.
