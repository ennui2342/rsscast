# Player test app (spike)

One post inside an Android app, to test pocket playback, images over the lock screen, and skipping by section. Throwaway code: no server, no queue, no network access.

1. `python3 -I content/prepare.py article.html work/pieces.json`, then add `title`, `source` and `intro` to the JSON.
2. Run `content/synthesise.py work` in a container with Kokoro. It writes `work/post.wav` and `work/post.json` (timings).
3. Put `post.json`, `post.ogg` and the images (`1.jpg`, `2.jpg`, ...) in `app/src/main/assets/post/`. Git ignores them, because they're other people's work.
4. `docker build -t rsscast-android-build:0.1 - < Dockerfile`, then `./build.sh testDebugUnitTest assembleDebug`.

The signing key is made on the first build and isn't in git. A build with a new key can't update an installed copy; uninstall it first.

The tests run offline. Put the two `android-all-instrumented` jars they name (14 and 15) from Maven Central in `work/robolectric/`, once.

## Results (Pixel 11)

- Playback carried on with the screen off and never stopped by itself in a 10-minute test. A long walk is still to be tested.
- The app stays visible over the lock screen and works there. Leaving it needs the phone to be unlocked.
- Images that come back to back flew past, so version 0.2.0 lets you swipe through them without moving the audio.
