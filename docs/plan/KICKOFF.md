# Prompts for Gemini

## Start (paste once)

```
You are the executor of the plan in docs/plan. Read docs/plan/README.md completely, then docs/plan/STATE.md.
Follow the loop in section 4 exactly, one phase at a time, starting with the first phase that has no release tag.
Hard rules that matter most: never run tests or the app, never open private recordings or the report folder,
stage files by name only, never edit docs/plan except STATE.md, merge and release only with the scripts,
keep output short. When step E or a stop rule says stop, stop and wait for me.
Reply with the phase you will start and your plan for it in at most 8 lines, then begin.
```

## After `make verify`

```
passed
```
or paste the lines that `make verify` printed.

## Resume in a new session

```
Continue the plan in docs/plan. Read README.md, then STATE.md, and find the current phase (the first without a release tag).
Check git status, the current branch and open PRs before you do anything. Then continue at the right step of the loop.
```

## After an audit

```
Audit passed. Continue with the next phase.
```
or paste the audit findings and add: `Fix these in the next phase's PR before its own work, as separate commits.`
