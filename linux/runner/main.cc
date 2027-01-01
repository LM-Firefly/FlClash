#include "bridge.h"
#include "my_application.h"

#ifdef GDK_WINDOWING_X11
#include <X11/Xlib.h>
#endif

int main(int argc, char** argv) {
#ifdef GDK_WINDOWING_X11
  // libX11 enables its own locking only from 1.8 on. Nothing in the app calls
  // libX11 off the main thread now that the tray speaks D-Bus, but a plugin
  // that did would abort the process on an older release.
  XInitThreads();
#endif
  if (!g_strv_contains(argv, "--login")) {
    // An app about to end does so first, and is not handed this launch.
    if (auto* make_way = bridge_function<void()>("flclash_make_way")) {
      make_way();
    }
  }
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
