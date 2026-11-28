#ifndef RUNNER_SOUND_PLAYER_H_
#define RUNNER_SOUND_PLAYER_H_

#include <windows.h>
#include <mmsystem.h>

#include <cstdint>
#include <memory>
#include <string>
#include <unordered_map>
#include <vector>

// Lightweight polyphonic Win32 waveOut player for bundled 16-bit PCM WAV
// sound effects under <exe_dir>\data\flutter_assets\assets\sounds\.
//
// Designed for UI-thread calls only (Flutter MethodChannel handler):
// waveOutWrite streams asynchronously in the Windows audio subsystem while
// finished voices are reaped lazily on subsequent Play/StopAll calls without
// spawning background threads or callbacks.
class SoundPlayer {
 public:
  SoundPlayer() = default;
  ~SoundPlayer();

  SoundPlayer(const SoundPlayer&) = delete;
  SoundPlayer& operator=(const SoundPlayer&) = delete;

  bool Play(const std::string& name, double volume);
  void StopAll();

 private:
  struct CachedWav {
    WAVEFORMATEX format{};
    std::vector<int16_t> samples;
  };

  struct ActiveVoice {
    HWAVEOUT handle = nullptr;
    WAVEHDR header{};
    std::vector<int16_t> scaled_samples;
  };

  static bool IsValidSoundName(const std::string& name);
  static std::wstring ResolveSoundPath(const std::string& name);
  bool LoadWav(const std::string& name, CachedWav* out_wav);
  void ReapFinishedVoices();
  static void CloseVoice(ActiveVoice* voice, bool reset);

  std::unordered_map<std::string, CachedWav> cache_;
  std::vector<std::unique_ptr<ActiveVoice>> voices_;
};

#endif  // RUNNER_SOUND_PLAYER_H_
