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
script/test-nightly                     # tests the nightly script with stand-ins for Docker and the server
```

| Variable | For |
|---|---|
| `RSSCAST_URL`, `WORKER_TOKEN` | The server, and the worker's token for it |
| `CLAUDE_CODE_OAUTH_TOKEN` | The Claude subscription. Never an API key |
| `CLAUDE_MODEL` (`sonnet`) | The model that chooses and labels |
| `NIGHT_MINUTES` (140) | When to stop |
| `VOICE_PROCESSES` (1), `VOICE_THREADS` (8), `VOICE_MEMORY` (`3g`) | How much of the Mac the voice may use. Each process needs up to 3 GB |

It exits 0 when the night finished, 3 when Claude's login doesn't work, and 1 for anything else. The log names articles by number only.

## Every night

The Mac's scheduler starts `script/nightly` at 02:15, through the `rsscast-night` pipeline in `ennui2342/agents`, from its own clone of `main`. The script:
- reads `RSSCAST_URL` and `WORKER_TOKEN` from the file named by `RSSCAST_ENV`;
- asks the server its version and downloads the images of that version. If that fails or takes over 45 minutes, it uses the newest pair it already has;
- takes the download's time off the night's 140 minutes, so the end doesn't move, and stops a worker that hangs;
- removes its containers whatever happened, and older images after a good night.

A failure files a task and posts to Discord. A night that never started is noticed by the server at 04:50.

## How it goes

1. **Select** (`selector.rb`). Claude sorts the candidates into a ranked list and those that don't fit. Code checks the answer, and asks once more if it's unusable.
2. For each article from the top, until the queue is full or time runs out:
   1. **Split** it into numbered paragraphs, images and tables (`document.rb`).
   2. **Label** it (`labels.rb`): who says what, and what's clutter. Claude answers with numbers and names, never text. An impossible answer is replaced by plain rules.
   3. **Fetch images** (`pictures.rb`) from public HTTPS addresses only, and save them afresh as JPEGs.
   4. **Script** it (`script.rb`): what's said, in which voice, with what pauses. `speech.rb` holds the only changes ever made to the words.
   5. **Record** it (`recording.rb`), noting when each item starts, and upload it.

An article that fails is skipped with its reason, and the server gives up on it after three nights. If nothing could be made, the night has failed.
