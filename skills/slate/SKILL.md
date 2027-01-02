---
name: slate
description: Add and list tasks and notes in Slate, the user's bullet journal, through the Slate MCP. Use when asked to add to Slate, capture a to-do or note, or check today's or unread items.
---

# Slate

Slate is the user's bullet journal. The Slate MCP server has two tools:

- `list_rows` reads tasks and notes that aren't archived.
- `add_row` adds one task or note. It starts unread.

No tool edits or deletes a row, so check the text before you add it. If the tools are missing, tell the user the Slate MCP is not connected.

## Reading

Filter `list_rows` to what was asked. Filters combine.

- `view`: `today` (pinned, due within 3 days, tagged Today, or notes written today) or `unread`.
- `group`: `inbox`, `weekly`, `quarterly` or `future`.
- `tag`: a hashtag used in the text.

## Adding

1. Call `list_rows` first. If a row already covers the item, tell the user and don't add a duplicate.
2. Write the title and body, then apply the `unslop` skill to them.
3. Call `add_row`, once per todo. Don't pack several todos into one row.

| Argument | Value |
| --- | --- |
| `text` | The row text, laid out as below |
| `kind` | `task` (default) for something to do, `note` for something to remember |
| `group` | `inbox` (default) unless the user names another |
| `deadline` | `YYYY-MM-DD`, tasks only, only if the user gave a date |
| `today` | `true`, tasks only, only if the user wants it done today |

### Row text

The first line of `text` is the title. The lines below it are the body. When there is a body, leave one blank line between it and the title. The list shows only the title, and the body stays hidden until the user opens the row.

- **Title.** Keep it short and make it make sense on its own. Start a task with a verb and name the thing to act on. For a note, say what was learned or decided. No links, and no Markdown.
- **Body.** Add the detail needed to act. Leave it out if the title says everything.
- **Length.** The title and body together are at most 200 characters. Links and hashtags don't count.
- **Bottom.** Put every link and hashtag below the description. Links come first, one per line, then one line of hashtags.
- **Pull requests.** Write the full URL, never `#123` or `PR 123`.

Slate highlights some Markdown in the body:

- `- item` or `1. item` for steps. Use a list when there are two or more.
- `**words**` for bold. Use it rarely.
- Bare `https://` URLs and `[name](https://...)` become links.

Headings, code blocks and tables show as plain characters, so don't use them.

Example:

```
Review and merge the Slate skill

Lets agents in the t3code image add tasks and notes.

https://github.com/owner/repo/pull/123
#AI
```

### Thread link

Add a link to the T3 Code thread when the user will need the conversation to act on the row. This includes asking to be reminded to return to, resume or finish this thread, and follow-ups whose context is only in the conversation. Leave it out for unrelated items, such as an errand mentioned in passing.

To get the link for the current thread:

1. Call `t3_thread_list` with `limit: 1` and take `currentThreadId`.
2. Call `t3_thread_read` with that id and `limit: 1`, and take `thread.link`.

For another thread, find its id with `t3_thread_list` or `t3_thread_search`, then do step 2.

`link` is Markdown, `[title](t3-thread://...)`. Slate only links `https://` URLs, so the thread link shows as plain text. Put only the `t3-thread://` URL in the body, copied exactly, with the other links at the bottom. It doesn't count toward the 200 characters. Never build the URL yourself. If the T3 Code tools are missing, add the row without it and tell the user.

Example:

```
Finish testing the Slate skill

Decide whether to commit it.

t3-thread://v2/<environment-id>/<thread-id>
#AI
```

## Replying

When you show pull requests to the user, including ones found in existing rows, give the full URL, not `#123`.
