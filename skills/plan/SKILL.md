---
name: plan
description: Plans a piece of work with the developer and writes it as tickets on a board. Use before building anything larger than a small fix, or when asked to plan, scope or break work into tickets.
---

# Plan work into tickets

Work out with the developer what will be built, then write the board. Write no ticket and no code until they confirm the plan.

## 1. Settle it

Read first: the code involved, the board if there is one, `.scratch/answers.md`. Don't ask what those already answer.

Then ask, a few questions at a time, each with the answer you would pick and why. Go on until you can say what works when this is done, how each part is proven, and what is left out. For a document, settle its content: the reader, each section and what it says, and where the facts come from.

## 2. Cut it

- Each ticket works from end to end and can be checked alone. Layers ("all the models", then "all the endpoints") can't.
- One ticket changes one repository.
- A change that touches everything goes in three steps: add the new way beside the old, move callers over, remove the old.
- A ticket is blocked only by one whose result it needs.
- Work only the developer can do (an account, an approval, a call) is its own ticket, with `**Owner:** me`.
- Group the tickets that one test on the deployed environment proves together into a batch. If that test needs something built, that is a ticket of the batch.

## 3. Confirm, then write

Show the tickets as a short list: title, what works after it, what blocks it, its batch. When the developer agrees, write the board as the `ithaca:boards` skill describes.
