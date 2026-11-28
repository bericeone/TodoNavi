#include "sound_player.h"

#include <algorithm>
#include <cmath>
#include <cstring>

namespace {

constexpr size_t kMaxWavFileBytes = 4 * 1024 * 1024;
constexpr size_t kMaxConcurrentVoices = 8;

uint16_t ReadLe16(const uint8_t* ptr) {
  return static_cast<uint16_t>(ptr[0]) |
         static_cast<uint16_t>(static_cast<uint16_t>(ptr[1]) << 8);
}

uint32_t ReadLe32(const uint8_t* ptr) {
  return static_cast<uint32_t>(ptr[0]) |
         (static_cast<uint32_t>(ptr[1]) << 8) |
         (static_cast<uint32_t>(ptr[2]) << 16) |
         (static_cast<uint32_t>(ptr[3]) << 24);
}

}  // namespace

SoundPlayer::~SoundPlayer() { StopAll(); }

bool SoundPlayer::IsValidSoundName(const std::string& name) {
  if (name.empty() || name.size() > 64) return false;
  for (const char ch : name) {
    const bool ok = (ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9') ||
                    ch == '_' || ch == '-';
    if (!ok) return false;
  }
  return true;
}

std::wstring SoundPlayer::ResolveSoundPath(const std::string& name) {
  wchar_t module_path[MAX_PATH];
  const DWORD len = ::GetModuleFileNameW(nullptr, module_path, MAX_PATH);
  if (len == 0 || len >= MAX_PATH) return {};
  std::wstring dir(module_path, len);
  const size_t sep = dir.find_last_of(L"\\/");
  if (sep == std::wstring::npos) return {};
  dir.resize(sep);
  std::wstring wide_name(name.begin(), name.end());
  return dir + L"\\data\\flutter_assets\\assets\\sounds\\" + wide_name + L".wav";
}

bool SoundPlayer::LoadWav(const std::string& name, CachedWav* out_wav) {
  const std::wstring path = ResolveSoundPath(name);
  if (path.empty()) return false;

  HANDLE file = ::CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ,
                              nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL,
                              nullptr);
  if (file == INVALID_HANDLE_VALUE) return false;

  LARGE_INTEGER file_size{};
  if (!::GetFileSizeEx(file, &file_size) || file_size.QuadPart < 44 ||
      static_cast<uint64_t>(file_size.QuadPart) > kMaxWavFileBytes) {
    ::CloseHandle(file);
    return false;
  }

  const size_t byte_count = static_cast<size_t>(file_size.QuadPart);
  std::vector<uint8_t> raw(byte_count);
  DWORD bytes_read = 0;
  const BOOL ok = ::ReadFile(file, raw.data(), static_cast<DWORD>(byte_count),
                             &bytes_read, nullptr);
  ::CloseHandle(file);
  if (!ok || bytes_read != byte_count) return false;

  if (std::memcmp(raw.data(), "RIFF", 4) != 0 ||
      std::memcmp(raw.data() + 8, "WAVE", 4) != 0) {
    return false;
  }

  bool found_fmt = false;
  bool found_data = false;
  WAVEFORMATEX format{};
  const uint8_t* pcm_ptr = nullptr;
  uint32_t pcm_bytes = 0;

  size_t pos = 12;
  while (pos + 8 <= raw.size()) {
    const uint8_t* chunk = raw.data() + pos;
    const uint32_t chunk_size = ReadLe32(chunk + 4);
    const size_t payload_pos = pos + 8;
    if (payload_pos > raw.size() || chunk_size > raw.size() - payload_pos) {
      break;
    }

    if (std::memcmp(chunk, "fmt ", 4) == 0 && chunk_size >= 16) {
      const uint8_t* f = raw.data() + payload_pos;
      format.wFormatTag = ReadLe16(f + 0);
      format.nChannels = ReadLe16(f + 2);
      format.nSamplesPerSec = ReadLe32(f + 4);
      format.nAvgBytesPerSec = ReadLe32(f + 8);
      format.nBlockAlign = ReadLe16(f + 12);
      format.wBitsPerSample = ReadLe16(f + 14);
      format.cbSize = 0;
      found_fmt = true;
    } else if (std::memcmp(chunk, "data", 4) == 0 && chunk_size >= 2) {
      pcm_ptr = raw.data() + payload_pos;
      pcm_bytes = chunk_size;
      found_data = true;
    }

    const size_t padded = static_cast<size_t>(chunk_size) + (chunk_size & 1U);
    if (padded > raw.size() - payload_pos) break;
    pos = payload_pos + padded;
  }

  if (!found_fmt || !found_data) return false;
  if (format.wFormatTag != WAVE_FORMAT_PCM || format.wBitsPerSample != 16 ||
      format.nChannels < 1 || format.nChannels > 2) {
    return false;
  }

  const size_t sample_count = pcm_bytes / sizeof(int16_t);
  out_wav->format = format;
  out_wav->samples.resize(sample_count);
  std::memcpy(out_wav->samples.data(), pcm_ptr,
              sample_count * sizeof(int16_t));
  return true;
}

void SoundPlayer::CloseVoice(ActiveVoice* voice, bool reset) {
  if (!voice || !voice->handle) return;
  if (reset) {
    ::waveOutReset(voice->handle);
  }
  if ((voice->header.dwFlags & WHDR_PREPARED) != 0) {
    ::waveOutUnprepareHeader(voice->handle, &voice->header, sizeof(WAVEHDR));
  }
  ::waveOutClose(voice->handle);
  voice->handle = nullptr;
}

void SoundPlayer::ReapFinishedVoices() {
  voices_.erase(
      std::remove_if(voices_.begin(), voices_.end(),
                     [](std::unique_ptr<ActiveVoice>& voice) {
                       if (!voice || !voice->handle) return true;
                       if ((voice->header.dwFlags & WHDR_DONE) != 0) {
                         CloseVoice(voice.get(), false);
                         return true;
                       }
                       return false;
                     }),
      voices_.end());
}

void SoundPlayer::StopAll() {
  for (auto& voice : voices_) {
    CloseVoice(voice.get(), true);
  }
  voices_.clear();
}

bool SoundPlayer::Play(const std::string& name, double volume) {
  if (!IsValidSoundName(name)) return false;
  ReapFinishedVoices();

  const double clamped = std::clamp(volume, 0.0, 1.0);
  if (clamped <= 0.001) return true;

  auto it = cache_.find(name);
  if (it == cache_.end()) {
    CachedWav loaded;
    if (!LoadWav(name, &loaded)) return false;
    it = cache_.emplace(name, std::move(loaded)).first;
  }
  const CachedWav& wav = it->second;
  if (wav.samples.empty()) return false;

  if (voices_.size() >= kMaxConcurrentVoices) {
    CloseVoice(voices_.front().get(), true);
    voices_.erase(voices_.begin());
  }

  auto voice = std::make_unique<ActiveVoice>();
  voice->scaled_samples.resize(wav.samples.size());
  for (size_t i = 0; i < wav.samples.size(); ++i) {
    const double scaled = static_cast<double>(wav.samples[i]) * clamped;
    const int32_t rounded = static_cast<int32_t>(std::lround(scaled));
    voice->scaled_samples[i] = static_cast<int16_t>(
        std::clamp(rounded, static_cast<int32_t>(-32768),
                   static_cast<int32_t>(32767)));
  }

  WAVEFORMATEX format = wav.format;
  const MMRESULT open_res = ::waveOutOpen(&voice->handle, WAVE_MAPPER, &format,
                                          0, 0, CALLBACK_NULL);
  if (open_res != MMSYSERR_NOERROR || !voice->handle) {
    voice->handle = nullptr;
    return false;
  }

  voice->header.lpData =
      reinterpret_cast<LPSTR>(voice->scaled_samples.data());
  voice->header.dwBufferLength =
      static_cast<DWORD>(voice->scaled_samples.size() * sizeof(int16_t));
  voice->header.dwFlags = 0;

  if (::waveOutPrepareHeader(voice->handle, &voice->header, sizeof(WAVEHDR)) !=
          MMSYSERR_NOERROR ||
      ::waveOutWrite(voice->handle, &voice->header, sizeof(WAVEHDR)) !=
          MMSYSERR_NOERROR) {
    CloseVoice(voice.get(), true);
    return false;
  }

  voices_.push_back(std::move(voice));
  return true;
}
