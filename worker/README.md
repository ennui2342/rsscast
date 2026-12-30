# Night worker

Runs on the Mac once a night. It asks the [server](../server) what there is, has Claude choose and label, has Kokoro read, and uploads each article as a package. It keeps nothing. The design is in [`docs/design.md`](../docs/design.md).

Two containers:
- **worker** (Ruby): everything except the sound. It reaches the server, Claude, and the public web for articles' images.
- **voice** (Python): Kokoro with its voices built in. Text in, sound out, and no internet access.

## Running it

Only Docker is needed.

```sh
docker compose run --rm --build test    # tests and lint
script/smoke-test                       # builds both images and has them read a sentence
docker compose run --rm worker          # a night
```

| Variable | For |
|---|---|
| `RSSCAST_URL`, `WORKER_TOKEN` | The server, and the worker's token for it |
| `CLAUDE_CODE_OAUTH_TOKEN` | The Claude subscription. Never an API key |
| `CLAUDE_MODEL` (`sonnet`) | The model that chooses and labels |
| `NIGHT_MINUTES` (140) | When to stop |
| `VOICE_PROCESSES` (1), `VOICE_THREADS` (8), `VOICE_MEMORY` (`3g`) | How much of the Mac the voice may use. Each process needs up to 3 GB |

It exits 0 when the night finished, 3 when Claude's login doesn't work, and 1 for anything else. The log names articles by number only.

## How it goes

1. **Select** (`selector.rb`). Claude sorts the candidates into a ranked list and those that don't fit. Code checks the answer, and asks once more if it's unusable.
2. For each article from the top, until the queue is full or time runs out:
   1. **Split** it into numbered paragraphs, images and tables (`document.rb`).
   2. **Label** it (`labels.rb`): who says what, and what's clutter. Claude answers with numbers and names, never text. An impossible answer is replaced by plain rules.
   3. **Fetch images** (`pictures.rb`) from public HTTPS addresses only, and save them afresh as JPEGs.
   4. **Script** it (`script.rb`): what's said, in which voice, with what pauses. `speech.rb` holds the only changes ever made to the words.
   5. **Record** it (`recording.rb`), noting when each item starts, and upload it.

An article that fails is skipped with its reason, and the server gives up on it after three nights. If nothing could be made, the night has failed.
