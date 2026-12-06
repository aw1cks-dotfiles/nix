---
name: tgrab
description: Use when you need the text of a YouTube video (transcript), a Twitter/X post or a Bluesky post from its URL. Those pages need a browser or a login, so web fetch tools fail on them; `tgrab` returns plain text instead. Not for other sites or pages that need JavaScript rendering or authentication.
license: MIT
---

# tgrab

`tgrab <url>` prints the text of a YouTube transcript, a Twitter/X post or a Bluesky
post. It detects the service from the URL. `tgrab --help` is the full contract:
supported URL patterns and output format per service.

## Use it for

| Service     | URL forms                                                                                     | Output                                              |
| ----------- | --------------------------------------------------------------------------------------------- | --------------------------------------------------- |
| YouTube     | `youtube.com/watch?v=`, `youtu.be/`, `youtube.com/embed/`, `youtube.com/v/`, `m.youtube.com/watch?v=` | `# <title>`, then `[M:SS] text` per caption line    |
| Twitter / X | `x.com/<user>/status/<id>`, `twitter.com/<user>/status/<id>`                                  | `@username:`, a blank line, then the post text      |
| Bluesky     | `bsky.app/profile/<handle-or-did>/post/<id>`                                                  | `@handle on Bluesky:`, a blank line, then the text  |

```sh
tgrab https://www.youtube.com/watch?v=dQw4w9WgXcQ
tgrab --lang ja https://youtu.be/dQw4w9WgXcQ   # transcript language
tgrab https://x.com/user/status/1234567890
tgrab https://bsky.app/profile/user.bsky.social/post/abc123
```

## Rules

- Reach for `tgrab` before a browser tool when the URL matches a pattern above.
- Transcripts can be long. Run `tgrab` in a subagent, or redirect to a file and read
  only the part you need, so the main context stays small.
- Only post URLs and video URLs work; profiles, timelines, playlists and search pages
  do not.
- On an unsupported URL, a missing transcript or a deleted post, `tgrab` exits with an
  error. Report it; do not invent the content.
- If `tgrab` is not on `PATH`, say so and use a browser tool; do not fetch it ad hoc
  (for example with `nix run`).
- For pages that need JavaScript rendering or a login, `tgrab` cannot help; use a
  browser tool instead.
