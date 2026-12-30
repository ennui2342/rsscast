# rsscast

Keep up with long-form writing by listening to it.

The best analysis is often long, and there's far more of it than anyone can read. rsscast goes through the articles in an RSS reader, picks the ones that deserve your limited time, and reads them aloud, in full, on your phone. You follow as many feeds as you like; your only jobs are to listen, skip and say what you think.

**Status:** early. The risky parts have been tested, the [design](docs/design.md) is settled, and the [server](server), the [night worker](worker) and the [app](app) work, though not yet together on a real phone.

## How it works

1. **Collect** unread articles from [FreshRSS](https://freshrss.org).
2. **Select** with Claude: a ranked queue of whole articles. Length counts in an article's favour.
3. **Prepare** the text for speech: remove buttons, footnotes and contents lists, and work out who is being quoted. The article is never summarised or reworded.
4. **Speak** it with [Kokoro](https://huggingface.co/hexgrad/Kokoro-82M), an open text-to-speech model, with other voices for the people quoted.
5. **Listen** in a small Android app that shows each image when the reading reaches it, over the lock screen, and skips by section.
6. **Learn** from what's finished and skipped, and mark it read in FreshRSS.

## What the tests showed

- Kokoro takes 0.3 to 0.4 minutes per minute of audio in a container on an M4 Max, so a day's listening is made in well under an hour.
- A narrator who names each speaker, and alternating voices for the quotes, make even a quote-heavy post easy to follow.
- Many posts depend on their images, so the player shows them in time with the audio. No podcast player tried could do that without misusing chapters.
- An Android app can stay visible over the lock screen, so a glance needs no unlocking.

The test app is in [`spikes/player-app`](spikes/player-app).

## What isn't here

Articles, their audio and their images belong to their authors, so none are in this repository or in any published image. Personal settings, such as the interest profile, feeds and listening history, aren't either.
