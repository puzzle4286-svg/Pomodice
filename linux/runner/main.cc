#include <stdlib.h>

#include "my_application.h"

int main(int argc, char** argv) {
  // GNOME on Wayland ignores "always on top", window positions and
  // activation requests from apps. Under XWayland all of them work, so
  // use X11 unless the user chose a backend themselves.
  setenv("GDK_BACKEND", "x11", 0);
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
