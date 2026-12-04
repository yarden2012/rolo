#include <cstring>

#include "my_application.h"

namespace {

// GStreamer's automatic audio output tries PulseAudio/PipeWire, ALSA and OSS
// first, then OpenAL. When none of the first ones can reach a sound server,
// OpenAL Soft throws a C++ exception nobody catches and the whole process
// aborts, so a ringing timer would crash Rolo. Taking OpenAL out of the
// automatic choice makes GStreamer fall back to a silent output instead.
// This has to happen before GStreamer starts, which the audio plugin does
// while the window is being created.
void KeepAudioAwayFromOpenAL() {
  const gchar* ranks = g_getenv("GST_PLUGIN_FEATURE_RANK");
  if (ranks != nullptr && strstr(ranks, "openalsink") != nullptr) {
    return;  // Someone chose a rank for it on purpose.
  }
  g_autofree gchar* value =
      ranks != nullptr && *ranks != '\0'
          ? g_strconcat(ranks, ",openalsink:NONE", nullptr)
          : g_strdup("openalsink:NONE");
  g_setenv("GST_PLUGIN_FEATURE_RANK", value, TRUE);
}

}  // namespace

int main(int argc, char** argv) {
  KeepAudioAwayFromOpenAL();
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
