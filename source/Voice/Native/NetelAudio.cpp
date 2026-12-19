// One instance per audio thread. No C++ types or exceptions cross the ABI.
#include <cstdint>
#include <memory>
#include "api/scoped_refptr.h"
#include "modules/audio_processing/include/audio_processing.h"

#ifdef _WIN32
#define API extern "C" __declspec(dllexport)
#else
#define API extern "C" __attribute__((visibility("default")))
#endif

namespace {
constexpr int rate = 48000;
constexpr int samples = rate / 100;
struct Processor {
  rtc::scoped_refptr<webrtc::AudioProcessing> apm{webrtc::AudioProcessingBuilder().Create()};
  webrtc::AudioProcessing::Config config;
  webrtc::StreamConfig mono{rate, 1};
  int16_t scratch[samples];
};

template<class Operation>
int invoke(Processor* p, Operation operation) noexcept {
  if (!p) return -1;
  try { return operation(); }
  catch (...) { return -1; }
}

int configure(Processor* p, int value, bool& enabled) {
  if (value != 0 && value != 1) return -1;
  enabled = value != 0;
  p->apm->ApplyConfig(p->config);
  return 0;
}
}

API Processor* APM_Create(int frequency, int channels) noexcept {
  if (frequency != rate || channels != 1) return nullptr;
  try {
    auto p = std::make_unique<Processor>();
    if (!p->apm || p->apm->Initialize() != 0) return nullptr;
    return p.release();
  } catch (...) { return nullptr; }
}

API void APM_Destroy(Processor* p) noexcept { delete p; }

API int APM_SetEchoCancellation(Processor* p, int value) noexcept {
  return invoke(p, [&] { return configure(p, value, p->config.echo_canceller.enabled); });
}
API int APM_SetNoiseSuppression(Processor* p, int value) noexcept {
  return invoke(p, [&] { return configure(p, value, p->config.noise_suppression.enabled); });
}
API int APM_SetGainControl(Processor* p, int value) noexcept {
  return invoke(p, [&] { return configure(p, value, p->config.gain_controller2.enabled); });
}
API int APM_SetStreamDelayMs(Processor* p, int delay) noexcept {
  return invoke(p, [&] { return p->apm->set_stream_delay_ms(delay); });
}
API int APM_ProcessRender(Processor* p, const int16_t* data, int count) noexcept {
  if (!data || count != samples) return -1;
  return invoke(p, [&] {
    return p->apm->ProcessReverseStream(data, p->mono, p->mono, p->scratch);
  });
}
API int APM_ProcessCapture(Processor* p, int16_t* data, int count) noexcept {
  if (!data || count != samples) return -1;
  return invoke(p, [&] {
    return p->apm->ProcessStream(data, p->mono, p->mono, data);
  });
}
