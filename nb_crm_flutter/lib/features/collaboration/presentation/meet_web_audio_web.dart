import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

web.AudioContext? _meetUnlockCtx;
web.HTMLAudioElement? _meetSilentAudio;

/// True when the web app is running as an installed PWA / desktop app window
/// (or another non-browser-tab display mode where autoplay is stricter).
bool isMeetStandaloneDisplayMode() {
  try {
    final modes = <String>[
      '(display-mode: standalone)',
      '(display-mode: minimal-ui)',
      '(display-mode: fullscreen)',
      '(display-mode: window-controls-overlay)',
    ];
    for (final query in modes) {
      if (web.window.matchMedia(query).matches) return true;
    }
    final nav = web.window.navigator as JSObject;
    final standalone = nav.getProperty('standalone'.toJS);
    if (standalone.isA<JSBoolean>() && (standalone as JSBoolean).toDart) {
      return true;
    }
  } catch (_) {}
  return false;
}

/// Resume AudioContext and play a near-silent clip while a user gesture is
/// still active. Required for LiveKit remote `<audio>` playback in Chrome/Edge
/// installed PWAs (`display-mode: standalone`), which block unmuted autoplay.
Future<void> unlockMeetWebAudio() async {
  try {
    _meetUnlockCtx ??= web.AudioContext();
    final ctx = _meetUnlockCtx!;
    if (ctx.state == 'suspended') {
      await ctx.resume().toDart;
    }
    // Tiny oscillator into a near-silent gain — counts as HTML/WebAudio unlock.
    try {
      final osc = ctx.createOscillator();
      final gain = ctx.createGain();
      gain.gain.value = 0.0001;
      osc.connect(gain);
      gain.connect(ctx.destination);
      osc.start();
      osc.stop(ctx.currentTime + 0.03);
    } catch (_) {}

    if (_meetSilentAudio == null) {
      final el = web.HTMLAudioElement();
      // Minimal valid silent WAV (very short).
      el.src =
          'data:audio/wav;base64,UklGRiQAAABXQVZFZm10IBAAAAABAAEAESsAACJWAAACABAAZGF0YQAAAAA=';
      el.preload = 'auto';
      el.volume = 0.01;
      _meetSilentAudio = el;
    }
    final audio = _meetSilentAudio!;
    try {
      audio.currentTime = 0;
      await audio.play().toDart;
      audio.pause();
    } catch (_) {}
  } catch (_) {}
}
