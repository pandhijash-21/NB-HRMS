import 'package:flutter_test/flutter_test.dart';
import 'package:nb_crm_flutter/features/collaboration/presentation/meet_helpers.dart';
import 'package:nb_crm_flutter/features/collaboration/presentation/meet_web_audio.dart';

void main() {
  group('Meet PWA / web audio unlock helpers', () {
    test('permissions policy includes autoplay and display-capture for Meet', () {
      expect(kMeetWebPermissionsPolicy, contains('microphone=(self)'));
      expect(kMeetWebPermissionsPolicy, contains('camera=(self)'));
      expect(kMeetWebPermissionsPolicy, contains('autoplay=(self)'));
      expect(kMeetWebPermissionsPolicy, contains('display-capture=(self)'));
    });

    test('non-web never needs gesture unlock banner', () {
      expect(
        meetWebAudioNeedsUserUnlock(
          isWeb: false,
          canPlaybackAudio: false,
          playbackStatusPlaying: false,
          standaloneDisplayMode: true,
        ),
        isFalse,
      );
    });

    test('web shows unlock when LiveKit reports playback blocked', () {
      expect(
        meetWebAudioNeedsUserUnlock(
          isWeb: true,
          canPlaybackAudio: false,
          playbackStatusPlaying: false,
        ),
        isTrue,
      );
      expect(
        meetWebAudioNeedsUserUnlock(
          isWeb: true,
          canPlaybackAudio: true,
          playbackStatusPlaying: false,
        ),
        isTrue,
      );
    });

    test('web with healthy playback does not show unlock banner', () {
      expect(
        meetWebAudioNeedsUserUnlock(
          isWeb: true,
          canPlaybackAudio: true,
          playbackStatusPlaying: true,
          standaloneDisplayMode: true,
        ),
        isFalse,
      );
    });

    test('stub unlock + standalone helpers are safe on VM tests', () async {
      expect(isMeetStandaloneDisplayMode(), isFalse);
      await expectLater(unlockMeetWebAudio(), completes);
    });

    test('meet route flags still parse voice/auto for PWA deep links', () {
      final direct = meetRouteFlags(Uri.parse('/meet/r/abc?voice=1&auto=1'));
      expect(direct.voice, isTrue);
      expect(direct.auto, isTrue);
      expect(sanitizeMeetCode('ABC-123'), 'abc-123');
    });
  });
}
