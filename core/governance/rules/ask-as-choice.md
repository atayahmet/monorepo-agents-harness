# Ask as a choice first — free text is the last resort

## **When you ask the developer for input, offer a choice list if the answer is one of a few known options**

Many questions have a short list of valid answers: a workspace that exists, a yes or no, a branch
name you propose. Free text makes the developer type more. It also allows answers the flow cannot
use, such as a workspace that does not exist. A choice list shows the valid answers and gives a clear
default.

## Decide in this order

1. **Does the answer change the outcome?** If not, ask no question. Use the conventional default and say
   so in the final report.
2. **Is the answer one of a known, finite set?** Then ask a selectable question (a choice list).
3. **Is the answer an open value?** A new slug, a description, a ticket key. Then ask in writing.

## The choice list

- Give 2–4 options.
- Put the recommended option first. End its label with "(Recommended)".
- Add one short line per option that says what happens if it is picked.
- Keep a way to type another answer ("Other"), except on a confirmation list (see below). Do not add an
  "Other" option the tool already adds.
- A set of one option is not a list: ask it as a yes/no.
- A set larger than 4: show the top candidates and leave the rest to "Other". Do not list everything.
- Ask one thing per question. Do not bundle two consents into one list.

## What does not change

- **A question a skill or gate requires is still asked.** Step 1 above ("ask no question") applies only
  to details no skill requires. This rule changes how a required question is asked, never whether.
  Examples: the intent workspace, branch and commit questions, "Enable plan mode?", the worktree
  consent.
- **Hard-to-reverse or outward-facing actions keep an explicit yes/no confirmation.** Examples: push,
  open a pull request, merge, delete, write a file the developer did not ask for. A choice list is a
  fine way to ask it, but the answer must be given in the current turn. A confirmation list has Yes and
  No only. An answer that is neither (for example free text typed under "Other") is not a yes: ask
  again, or treat it as a no.
- **A skill's own "no write before an in-turn answer" rule stays.** A choice list does not replace it.
- **Do not ask about small details.** Only ask when the answer changes the result.
- **Unattended runs.** When no developer can answer, behave as the skill says today: use a default only
  where the skill allows one, and otherwise stop.

## Agents

- **Claude Code:** use the `AskUserQuestion` tool.
- **Any other agent:** use its selectable-question tool when it has one. If it has none, print a
  numbered list with the recommended option first, and take the number as the answer. Do not invent a
  tool name.

## Examples (bad → good)

Bad: "Which workspace should this intent be filed under?" (the developer types a name.)

Good: ask a choice list: `apps/api (Recommended)`, `apps/web`, `packages/ui`. "Other" lets the
developer type a workspace that is not listed.

Bad: "Do you want me to create a branch for this intent?" (open text for a yes or no.)

Good: ask a choice list: "Create `intent/add_login_form` (Recommended)" or "Stay on the current branch".

Bad: ask "Which slug do you want?" when any short slug would do.

Good: pick a slug and say which one you used in the final report. Ask only if the slug changes the result.

## Applies to

- Every skill, command and prompt that asks the developer for input.
