# FlowMusic Android media key support

The source for [audio_service 0.18.19](https://pub.dev/packages/audio_service/versions/0.18.19) is distributed under the [included MIT license](LICENSE). This directory contains the Flutter library and the Android and Darwin platform sources. The upstream example, tests and Gradle wrapper are omitted.

In `AudioService.MediaSessionCallback.onMediaButtonEvent` the original implementation maps separate hardware Play and Pause actions to the same click. FlowMusic preserves the exact commands. Only Play/Pause and Headset Hook toggle, and repeat events do not change tracks. Invalid events are ignored.

A local `SessionHost` callback passes the app's framework MediaSession token to its own launcher widgets. The observer is detached on service teardown. A pause releases the partial wake lock even while the foreground notification remains available. Stop leaves foreground mode immediately, including when the UI is still bound. The Dart library uses `flutter/widgets.dart` for its widget bridge, avoiding Flutter 3.50's deprecated Material import.

The default network artwork cache is lazy. Local file and content URIs can be published without opening a second SQLite database at startup. A custom cache manager still takes precedence for remote artwork.

When updating this dependency, repeat the Android test with two consecutive PLAY events and two PAUSE events, also while the Flutter activity is in the background. Verify previous, next, stop and single headset clicks independently. Do not modify the system Pub cache.
