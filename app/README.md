# The app

An Android app (12 or newer) that keeps the queue on the phone and plays it: over the lock screen, with each picture appearing when the reading reaches it. It talks to the [server](../server) and nothing else. The [design](../docs/design.md) says why it works the way it does.

## Using it

On first opening it asks for the server's address, which must be `https`, and the app token (`APP_TOKEN` on the server). A setup link gives it both, whether you open it or paste it into the address box:

    rsscast://setup?url=https%3A%2F%2Fserver.example%3A8443&token=…

It shows the address and saves nothing until you agree. The link holds the token, so treat it like a password.

The address and token stay in the app's private storage, are left out of backups, and the token is never shown again.

- **Queue.** Tap a post to play it. "made" is when the server last chose the queue and "checked" is when the phone last fetched it, so an old "made" means that a night's work didn't happen. Skipping asks first, because it's final, and offers to remove the post without counting that against it.
- **Player.** Swipe the pictures without moving the audio; they go back to following it six seconds after your last swipe. Tap a line to hear it, or the section's name to choose another. Headphone and lock screen buttons move by section.
- A post counts as finished once it has played into its last minute. The next one follows after a few seconds' break with three falling notes (`make-between-sound.py`); "next" cuts the break short.

It syncs on opening and about every two hours; Android decides exactly when. Files wait for Wi-Fi unless you allow mobile data, resume if interrupted, and are checked before use. A post that you've started stays on the phone even if it leaves the server's queue. What you finish or skip is kept until the server has taken it.

If something goes wrong, the queue screen says so. The walk log in settings records what the player and the sync did, naming posts only by id.

## Building

    ./build.sh                                      # tests, then build/outputs/apk/debug/rsscast-debug.apk
    ./build.sh testDebugUnitTest --tests '*Sync*'   # any Gradle tasks

Everything runs in a container, limited to 3 GB. The tests need no phone or server: Robolectric runs the real screens and player against a fake server with invented posts. On Arm Linux, and so on a Mac, Robolectric can't draw or open databases, so two sets of tests are skipped there and run in CI, which also keeps pictures of each screen (the `screens` artifact).

The debug app is called `org.ecafe.rsscast.debug` and installs beside the released one:

    adb install -r build/outputs/apk/debug/rsscast-debug.apk

## Releases

Android only updates an app with one signed by the same key, so the key must be made once and kept. **Losing it means uninstalling the app, and losing your places in each post.** There isn't one yet. To make it, somewhere outside the repository:

    keytool -genkeypair -keystore rsscast.jks -alias rsscast -keyalg RSA -keysize 4096 -validity 10000

Back it up with its password. The build reads:

| Variable | |
|---|---|
| `RSSCAST_VERSION` | `1.YYYYMMDD.RUN`. Android compares only the last part, so it must always go up |
| `RSSCAST_KEYSTORE` | Path to the key, as seen inside the container (`/src` is this folder) |
| `RSSCAST_KEYSTORE_PASSWORD` | |
| `RSSCAST_KEY_ALIAS` | `rsscast` unless set |
| `RSSCAST_KEY_PASSWORD` | The keystore's password unless set |

With those set, `./build.sh testReleaseUnitTest assembleRelease` makes `build/outputs/apk/release/rsscast-release.apk`. Without a key it makes an unsigned one, which won't install. Git ignores keys, and CI fails if one is ever committed.
