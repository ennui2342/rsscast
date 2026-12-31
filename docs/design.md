# Design

Status: agreed, 30 December 2026. It covers the three parts of rsscast and what passes between them.

## The idea in one paragraph

Listening time is fixed, at about an hour a day at 1.5x, or 90 minutes of audio. The number of feeds isn't. So rsscast keeps a **queue**, about three days deep, of whole articles worth hearing. Each night it re-ranks what's waiting and makes audio only for what's needed to fill the queue again. The phone downloads the queue, plays it offline and reports what was heard.

## The parts

| Part | Runs on | Does | Built with |
|---|---|---|---|
| **Server** | the cluster | Holds everything that must last: articles, the queue, listening history, voices, settings. The only part that talks to FreshRSS | Rails, Postgres, Solid Queue |
| **Night worker** | the Mac | Asks Claude to choose and label, makes the audio, uploads the result. Keeps nothing | Ruby for the steps, Python for Kokoro, both in containers |
| **App** | the phone | Downloads the queue, plays it, reports back | Kotlin, Media3 |

The worker and the app both call the server; it never calls them. So the Mac can be asleep and the phone out of signal, and the rest carries on.

## A night

Starts at 02:15 with a hard stop after 2½ hours, inside the cluster's 02:00–05:00 window for batch jobs.

1. **Collect** (server, hourly). New unread articles arrive from FreshRSS through its Google Reader API. Teasers, code-heavy posts and articles already dealt with are set aside, with the reason.
2. **Select** (worker). Claude sees each candidate's title, feed, length, opening and a passage from the middle, with the interest profile, the category's brief, and recent finishes and skips. At most 100 are shown: the queue, then the newest from each source in turn, so that a busy one can't crowd out the rest. Claude returns which fit, a ranked list of those, and for each a short description and the reason for its place. It also says which posts are parts of one series, and code puts those in the order they were published.
3. **Label** (worker). For each article about to be voiced, Claude sees its numbered paragraphs and returns labels only: who is speaking, and which paragraphs are clutter.
4. **Speak** (worker). Kokoro reads it, and the start time of every paragraph and image is recorded.
5. **Upload** (worker). Each article is one package. It joins the queue only when complete.
6. **Check** (server, 04:50). If no run finished tonight, or the queue is under a day deep, it raises an alert.

Articles already voiced stay in the queue, though their order can change. Making 90 minutes of audio takes about 35 minutes.

## Never reworded, and provably so

Claude never returns article text, only labels against paragraph numbers. Code builds the speech from the original, using a fixed list of changes: symbols and web addresses made speakable, emoji dropped, clutter removed.

If the labels would remove more than a tenth of an article's words, or name a paragraph that doesn't exist, they're rejected and plain rules are used instead. The narrator only says names that appear in the article. The app shows the original text, so any difference can be seen.

## Voices

- The narrator (`bf_emma`) reads the author and says the name of each person quoted.
- Another voice reads the quote. Claude labels each named speaker as female, male or unclear from the name and context. Unclear, handles and organisations can get any voice.
- **One person, one voice.** It's worked out from the name and feed, since two feeds' "Matt" may be different people, so nothing needs storing. Tapping a name in the app changes the voice; the server keeps those corrections.
- In an interview, the two speakers get a voice each, including where the text only marks who's talking by turns.
- These labels only pick a voice. They're private, and not treated as facts about anyone.

## The package

What the worker makes and the app plays: `manifest.json`, `audio.ogg` (Opus, about 14 MB an hour) and the images.

```json
{
  "schema": 1,
  "id": "0b7c…",
  "title": "An example", "author": "A. Writer", "feed": "Example Weekly",
  "url": "https://example.com/an-example",
  "description": "What it's about, in a sentence or two.",
  "duration_ms": 3532620,
  "items": [
    {"kind": "section", "t": 0, "text": "Introduction"},
    {"kind": "text", "t": 6200, "text": "…"},
    {"kind": "image", "t": 41800, "file": "1.jpg"},
    {"kind": "quote", "t": 43100, "text": "…", "speaker": "J. Example"},
    {"kind": "show", "t": 60400, "html": "<table>…</table>"}
  ]
}
```

- `t` is milliseconds from the start at normal speed. The player sets the speed.
- **Sections** are for skipping. **Images** have their own timeline. **`show`** is for what can't be read aloud, such as tables and code: it appears like an image does.
- The app ignores kinds it doesn't know, so new ones don't break old versions.

## The app

- **Queue:** title, feed, length at your speed, and the description. Reorder, or skip a post without playing it.
- **Player:** the test app's behaviour with a proper design. Images appear with a chime and can be swiped without moving the audio; text follows along; it shows over the lock screen. Between two posts there's a break of a few seconds with a closing sound, so that one doesn't run into the next.
- **Offline first:** downloads the queue on Wi-Fi, and keeps listening events until there's signal.
- **Weekly note:** what was passed over and why, with "I want that one" beside each, which marks it unread again and queues it.
- Tapping a speaker's name changes their voice for next time.

## What counts as heard

The app sends events, each with its own ID so sending twice is harmless: played from here to there, skipped a section, skipped the post, reached the end. The server works out the rest.

| Happens | Recorded as | In FreshRSS |
|---|---|---|
| Reaches the last minute | finished, with the share actually heard | marked read straight away |
| "Skip post" | skipped, and where | marked read straight away |
| "Remove, don't count it" | removed | marked read straight away |
| Stopped part-way | in progress, stays in the queue | unread |
| Read or starred elsewhere before it's started | leaves the queue | left alone |
| Suits rsscast, but not chosen for 14 days | passed over, listed in that week's note | marked read |
| Doesn't suit rsscast (see below) | set aside, with the reason | left alone |

**What rsscast may touch:**
- **Only the FreshRSS categories and feeds it's been given.** Nothing outside them is ever selected or marked read.
- **Each has its own brief.** One may take all news and analysis; another only long essays and criticism. A category's name is a label for its feeds, not a limit on subject. Whatever doesn't fit the brief, such as fiction, lists, short posts and teasers, stays unread for browsing in an ordinary reader.
- **Starred articles are never touched.**
- **Clearing can be undone** from the weekly note.

## Learning

**Listening is the feedback.** There are no thumbs to press: finishing a post, or skipping it and where, says enough.

What each signal is worth:

| Signal | Taken as |
|---|---|
| Finished | wanted, fully |
| Skipped early | not wanted |
| Skipped later | partly wanted, by the share heard |
| Removed | nothing: that's what it's for |
| Stopped without skipping | nothing: the walk ended |
| Skipped soon after another on the same news | nothing about taste: it was already covered |

There won't be many: one to three posts a day, so perhaps 50 a month. That's too few to train anything large, and it shapes the plan. **Claude's judgement stays the starting point, and what's learned corrects it,** a little at first and more as evidence builds.

1. **In words, from the start of step 2.** Recent finishes and skips go into the selection prompt, with how much was heard. It needs no training, and its reasons can be read.
2. **In numbers, once there are about 100 signals.**
   - **A map of articles.** A small open model on the Mac turns each article into a list of numbers (an embedding), so that similar articles sit close together. The text never leaves the Mac for this.
   - **Taste as a landscape, not a point.** Averaging everything liked into one vector would land between interests, near none of them. Instead each heard article raises or lowers the ground around it, and a new one is scored by where it falls. A Gaussian process does this with little data, and says how unsure it is. Feed and length go in beside the embedding, since a skip may be about either.
   - **The correction.** It learns only where listening differed from what Claude's ranking expected. Where it knows nothing, Claude's order stands. Older signals fade, as interests move.
3. **Staying curious.** It only hears about what it plays, so left alone it would narrow to more of the same. About one place in eight goes to something it's unsure of, such as a new feed or an odd subject. New feeds get at least three posts considered for the queue in their first month, then a report.

**It has to earn its place.** Every selection stores its prompt version, model and answers, and every article's text is kept. So a change, whether to the prompt or the numbers, is first replayed on past nights: does it predict the finishes and skips better than what's running now? If not, it isn't used. This also means nothing is lost by building the second stage later.

**It stays visible.** The weekly note says in a sentence or two what it thinks has changed ("more on how AI is used at work, less on chip exports"), and a reply corrects it.

## Security

- **Article text is untrusted.** Claude sees it with no tools, in a container with no access to the Mac's files, and its answers are checked against a schema. The worst a malicious article can do is get itself chosen or mislabelled.
- **Images** are fetched by the worker over HTTPS from public addresses only, with size and type limits, and re-encoded. HTML for `show` is reduced to plain tables and code, and the app runs no scripts.
- **Access** is over Tailscale only, never the open internet, with separate tokens for the worker and the phone. The phone's token can't upload packages; the worker's can't send listening events.
- **The repository is public.** Articles, audio, settings and history stay in the server's database and storage. CI fails if an audio file or a private path is committed.

## Releases

- One version for everything, `1.YYYYMMDD.RUN`, built by GitHub Actions for arm64 after CI passes on `main`. A merge is a release: Flux deploys each new server version, which is pushed last so that the worker's images already exist. Every Wednesday the same code is rebuilt with current OS security fixes. The worker asks the server which version it runs and uses the matching images, so they can't drift apart; if they can't be downloaded in time, last night's do.
- The app is a signed APK on GitHub Releases, installed and updated with Obtainium. The signing key is a GitHub secret with a backup, because losing it would mean reinstalling.
- Dependabot, the test job and deploy notices follow the usual setup from day one.

## When something breaks

| Failure | How it shows |
|---|---|
| The night run fails | The Mac pipeline's standard alert: a task and a Discord post |
| It never runs | The server's 04:50 check |
| FreshRSS refuses the login, or can't be reached | Alert after three failed hourly collections |
| Claude's login expires | The shared warning for all Mac pipelines |
| One article fails | It's skipped with its reason, and the rest of the night carries on |
| The phone hasn't synced | The app shows when the queue was last updated |

The queue is three days deep, so one bad night costs nothing.

## Order of work

Each step ends with something usable on a walk.

1. **A real queue.** Server, night worker, and an app that downloads the queue. Finished and skipped posts leave it, so that it refills, and are marked read in FreshRSS straight away. *Done when a week of mornings arrives without anyone touching it.*
2. **It keeps count.** The rest of the listening events, and using them in selection, in words. Learning in numbers follows once there's enough to learn from.
3. **It clears up.** Passed-over articles are marked read and listed in the weekly note, with "I want that one".
4. **Voices and polish.** Correcting voices, interviews, tables and code, and a proper design for the app.
5. **Talking back.** Voice notes tied to the place in the article, then acting on them. Needs its own design.

## Considered and rejected

- **A podcast feed with an existing player.** Images would have to be chapters, which breaks skipping, and a skip can't be told from a finish.
- **A web app.** Weaker at locked-screen playback, offline use and the microphone.
- **Speech on the cluster.** Its Raspberry Pis have better uses, and the Mac is idle at night.
- **Claude cleaning up the text itself.** Simpler, but there'd be no proof that nothing was reworded.
- **Voicing everything, then choosing.** Hours of audio nobody hears, and it gets worse with every new feed.

## To check while building

- Whether Android's new rules on verifying developers affect installing our own app in the UK.
- That playback survives an hour or more with the phone locked.
- How much of the Claude subscription a night uses. A selection of 46 articles took about 27,000 tokens; labelling long posts will take more.
