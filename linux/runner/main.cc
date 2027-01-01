#include "my_application.h"

#include <cstdlib>

int main(int argc, char** argv) {
  // On Ubuntu Wayland, GTK3 gtk_widget_hide() destroys the wl_surface and
  // leaves Flutter's FlView EGL surface permanently black on restore.
  // Using XWayland (GDK_BACKEND=x11) preserves the GL surface across
  // hide-to-tray / restore cycles reliably.
  if (std::getenv("DISPLAY") != nullptr &&
      std::getenv("GDK_BACKEND") == nullptr) {
    setenv("GDK_BACKEND", "x11", 0);
  }

  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
