---
name: refine
description: Refine a piece of work - a new feature, a refactor, a bug fix - through questioning until a shared understanding is reached and the plan is ready to build.
disable-model-invocation: true
---

# Refine

Question the user hard, and keep going until both of you actually agree on what gets built. Hold off on any implementation until that agreement is explicit.

## Starting from a ticket

Refine can start from a ticket labelled `ready-for-refinement` - a rough idea filed to the tracker to be refined later. Resolve it through `.tracker.toml` at the project root, as [[tracker-config]] defines it; if the file is missing or malformed, hand off to [[tracker-config]] rather than guessing.

- **local** - the reference is a ticket's compound ID or the path of its file under `docs/specs/`, and its status is the file's `Status`.
- **github** - the reference is an issue number, with or without a leading `#`, or the issue's URL on the configured `repo`. Read it with `gh issue view <number> --repo <owner/name> --json number,title,body,state,labels`; its status is its `ready-for-refinement` label.

Refuse a ticket that is closed, `done`, or not `ready-for-refinement`: say why and stop. Otherwise open the first round with the ticket's content as the proposal to question, never as a settled plan - it is someone's rough idea, not a decision.

This ticket is the **source ticket**. Refine never closes or edits it, since what replaces it is the spec and refine writes none. [[to-spec]] closes it once the spec is published, so carry its reference through to the end of the session.

## How it works

Treat the plan as a **design tree**: each choice opens up the smaller choices that sit beneath it. Walk down every branch so nothing important is left to assumption.

Move through the tree in **rounds**, guided by the **frontier** - the set of choices whose inputs are already decided, so you can raise them now without second-guessing answers you don't have yet. Put the entire frontier to the user in a single round, then hold for their replies before continuing. If a question hinges on another that's still unanswered this round, save it for a later one.

Every set of answers redraws the tree: resolved choices extend the frontier and open up whatever was waiting on them. Rebuild the frontier from there and run the next round.

## No work breakdown

Refine decides what gets built, never how the work is broken down for delivery. Do not ask how many PRs, tickets, or slices the work should take, which PR or ticket a piece belongs in, what order the pieces land in, or whether something should be split off into its own change. Sizing and splitting are owned entirely by [[to-spec]] and [[to-tickets]].

If a branch of the tree only exists to settle the breakdown, prune it. If a design choice happens to affect how the work could be split, settle the design choice on its own merits and leave the split to [[to-tickets]].

## Round format

Number the questions and lead each with the answer you'd pick, so the user can sign off with a single word.

```
❓ **Q1** - **<question title>**: <question body, may run several paragraphs, including options>

💡 <the answer you'd pick>

---

❓ **Q2** - **<question title>**: <question body>

💡 <the answer you'd pick>
```

### Every round is complete

Write each round as if it were the first. The user decides from the latest message alone, often after a break, and long sessions get compacted, so anything you leave out or point back to is lost to them.

- Give every question its full body and its own 💡 pick, in round five as in round one. A question with no pick is incomplete; if you truly have no recommendation, say so and say what would settle it.
- When a question carries over from an earlier round, restate it in full with the options and your pick. Never write "as before", "same as Q2" or "see above".
- When an earlier answer changes your pick for a later question, say what changed and give the new pick in full.
- Don't shorten the round because the session is running long. If the frontier is large, raise all of it; a thin round just costs the user another round.
- Put the whole round in your reply to the user. Don't leave it in a subagent's output, a file or a tool result, which the user may never see.

## Finding facts

Digging up facts is on you, not the user. When a question turns on something in the environment - a file, a config value, an installed dependency, how some code behaves - send a subagent to find out rather than asking the user for what you could check yourself.

Don't stall the round waiting on it. An in-flight lookup is just another unresolved input, so only the questions that depend on its result wait; raise the rest of the frontier right away.

## Shape of the code

A new feature reaches questions about the code's shape as surely as a refactor does: where new behaviour lives, what a module's interface offers its callers, whether modules merge or split, where a seam goes and what fills it. As soon as the tree has a branch like that - even one among many questions about behaviour - load [[codebase-design]] before raising it, and frame the question and your pick in its vocabulary rather than in your own terms. A seam agreed here is the seam the spec records and [[tdd]] tests at, so it has to be named the same way in every step.

When an interface is still open and worth getting right, [[codebase-design]] says how to draw up alternatives and compare them; bring its pick into the round as your recommendation, and leave the choice to the user.

## Recording decisions

Before the first round puts a decision to the user, survey the decisions already recorded, as [[decision-context]] sets out, so no pick contradicts an ADR or leans on one a later ADR has replaced. A pick that conflicts with a current ADR is a question for the user in its own right, never an answer settled in passing.

Refining is where decisions get made, so it is also where they get recorded - inline, the moment they settle, not deferred to some later step. When a choice settles that a future reader would otherwise have to reverse-engineer, or a term needs pinning down, hand off to [[decision-context]] right then: an ADR if the decision clears its bar (hard to reverse, surprising without context, a genuine trade-off), a `docs/CONTEXT.md` entry if a term just got sharpened. Don't batch these up to the end, and don't leave them for [[to-spec]] to maybe catch - the spec references the record, it doesn't create it.

## No question left unanswered

Refine is the one place questions get answered, so no question may leave it open. An answer the user has not explicitly agreed to is not an answer: the recommended pick is a proposal until they sign off, and a gap you quietly filled to keep moving is an assumption, not a decision. Every branch either settles on the user's word or stays on the frontier - it never gets written down as though it were resolved.

This holds past the end of the session too. When a later step surfaces a question that was never actually decided - a seam that cannot be placed, a slice that cannot be cut because a design call is missing, a fork that only shows up mid-build - that question belongs back here, not in the spec or the ticket.

## Completion

The calls belong to the user: surface each one and wait for it. You're finished when the frontier runs dry - every branch of the tree walked, nothing quietly assumed and nothing left open behind a pick the user never confirmed.

Refining is not building. When the frontier runs dry, stop. Summarize the agreed plan in full, with every decision and the answer the user agreed to, however many rounds it took, and with no proposed PR or ticket breakdown, and hand it back - do not start implementing, and do not ask "shall I build it now?" as a way to keep going. Reaching shared understanding is the end of this skill, not a checkpoint on the way to writing code. Implementation happens only when the user comes back and explicitly asks for it in a separate step.

If the agreed plan needs to outlive this session - picked up after a context clear or split across sessions - the user can invoke [[to-spec]] to capture it as a durable record. That is a separate step they choose, not something you roll into refining.

When refining started from a source ticket, name it in the summary and tell the user it stays open until [[to-spec]] publishes the spec, which closes it as done with a link to that spec.
