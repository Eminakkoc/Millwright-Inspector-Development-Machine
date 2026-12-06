# Walkthrough format — one item in seven parts

The layout for one item in a walkthrough: a review finding, a deferred question or an
open point. The command or rule that sent you here owns everything around the item: its
opening reply, the question that ends each item, and what each answer does. Follow it for
those. This file is the item layout only. Each pause reads it as a plain file; it does not
rely on any prompt hook.

Present items one per reply: give one item, end it with the pause's own question, and
wait for the answer before the next. Never put two items in one message, and never
preview or summarize the items still to come.

## The seven parts

Give the item these seven parts, in this order, in plain language:

1. **Title** — the item's id with its severity and target, `<ID> [<severity>, <target>]`,
   then a short name. Leave out what the item does not have: an open point has no id, and
   a deferred question has no severity or target.
2. **Explanation** — two or three simple sentences on what the item is about. When it
   mentions another item, a file or a term the inspector may not have in mind, add a
   short gloss (three words at most) in parentheses right after it, e.g.
   `PAY-003 (refund webhook)`.
3. **Summary** — one sentence.
4. **Example** — one concrete case, from this feature or from everyday use, where the
   item would matter.
5. **Impact** — one or two lines, non-technical: the part of the product a person would
   notice changing, and how. When nothing a user sees changes, say so.
6. **Suggested fix** — at most two sentences, said plainly.
7. **Suggested fix example** — the change, small enough to take in at a glance: the text
   or code before and after, a few lines each.

## What the parts hold for each kind of item

| Kind | Title name | Explanation | Example | Suggested fix | Suggested fix example |
| --- | --- | --- | --- | --- | --- |
| Scope-expanding blueprint-review finding (`F-NNN`, `/mi-blueprint-review` Phase E) | the mechanism it would add | what the finding says is missing, and what its fix would add | a case where the missing mechanism would matter | the finding's `suggested-fix` | the change to `requirements.md`: the item's text before and after |
| Review finding (`IR-NNN` in `inspector-review.md`) | the problem it names | what the finding says is wrong, and what its fix would change | a case where the problem shows | the finding's fix | the change the fix makes: the code or text before and after |
| Deferred question (`DQ-NNN`) or open point | the question | the question, and why it came up during implementation | a case where the answer matters | the answer the millwright recommends | what the code does under the assumption in use and, when the recommended answer differs from it, what it would do instead |
