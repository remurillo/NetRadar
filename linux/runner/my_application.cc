#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#include <libayatana-appindicator/app-indicator.h>
#include <limits.h>
#include <unistd.h>

#include <cstring>
#include <string>

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  GtkWindow* window;
  FlView* view;
  AppIndicator* tray_indicator;
  GtkWidget* tray_status_item;
  FlMethodChannel* tray_channel;
  gboolean close_to_tray;
  gboolean force_quit;
  gboolean start_minimized;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

static std::string get_executable_dir() {
  char exe_path[PATH_MAX];
  ssize_t exe_len = readlink("/proc/self/exe", exe_path, sizeof(exe_path) - 1);
  if (exe_len <= 0) return "";
  exe_path[exe_len] = '\0';
  std::string full(exe_path);
  auto slash = full.find_last_of('/');
  if (slash == std::string::npos) return "";
  return full.substr(0, slash);
}

static void show_and_present_window(MyApplication* self) {
  if (self->window == nullptr) return;
  self->start_minimized = FALSE;
  gtk_widget_show_all(GTK_WIDGET(self->window));
  gtk_window_deiconify(self->window);
  gtk_window_present_with_time(self->window, GDK_CURRENT_TIME);
  if (self->view != nullptr) {
    gtk_widget_queue_draw(GTK_WIDGET(self->view));
    gtk_widget_grab_focus(GTK_WIDGET(self->view));
  }
  if (self->tray_channel != nullptr) {
    fl_method_channel_invoke_method(self->tray_channel, "windowShown", nullptr,
                                    nullptr, nullptr, nullptr);
  }
}

static void on_tray_open_clicked(GtkMenuItem* item, gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  show_and_present_window(self);
}

static void on_tray_scan_clicked(GtkMenuItem* item, gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  if (self->tray_channel != nullptr) {
    fl_method_channel_invoke_method(self->tray_channel, "scanNow", nullptr,
                                    nullptr, nullptr, nullptr);
  }
}

static void on_tray_quit_clicked(GtkMenuItem* item, gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  self->force_quit = TRUE;
  g_application_quit(G_APPLICATION(self));
}

static gboolean on_window_delete_event(GtkWidget* widget,
                                       GdkEvent* event,
                                       gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  if (!self->force_quit && self->close_to_tray) {
    gtk_widget_hide(widget);
    if (self->tray_channel != nullptr) {
      fl_method_channel_invoke_method(self->tray_channel, "hiddenToTray",
                                      nullptr, nullptr, nullptr, nullptr);
    }
    return TRUE;  // Keep app running in background tray
  }
  return FALSE;
}

static void setup_system_tray(MyApplication* self, const std::string& data_dir) {
  self->tray_indicator = app_indicator_new(
      APPLICATION_ID, "app_icon", APP_INDICATOR_CATEGORY_APPLICATION_STATUS);
  if (!data_dir.empty()) {
    app_indicator_set_icon_theme_path(self->tray_indicator, data_dir.c_str());
  }
  app_indicator_set_icon_full(self->tray_indicator, "app_icon", "NetRadar");
  app_indicator_set_title(self->tray_indicator, "NetRadar");
  app_indicator_set_status(self->tray_indicator, APP_INDICATOR_STATUS_ACTIVE);

  GtkWidget* menu = gtk_menu_new();

  GtkWidget* open_item = gtk_menu_item_new_with_label("Abrir NetRadar");
  g_signal_connect(open_item, "activate", G_CALLBACK(on_tray_open_clicked),
                   self);
  gtk_menu_shell_append(GTK_MENU_SHELL(menu), open_item);

  GtkWidget* scan_item = gtk_menu_item_new_with_label("Escanear ahora");
  g_signal_connect(scan_item, "activate", G_CALLBACK(on_tray_scan_clicked),
                   self);
  gtk_menu_shell_append(GTK_MENU_SHELL(menu), scan_item);

  gtk_menu_shell_append(GTK_MENU_SHELL(menu), gtk_separator_menu_item_new());

  self->tray_status_item =
      gtk_menu_item_new_with_label("Vigilando red local...");
  gtk_widget_set_sensitive(self->tray_status_item, FALSE);
  gtk_menu_shell_append(GTK_MENU_SHELL(menu), self->tray_status_item);

  gtk_menu_shell_append(GTK_MENU_SHELL(menu), gtk_separator_menu_item_new());

  GtkWidget* quit_item = gtk_menu_item_new_with_label("Salir completamente");
  g_signal_connect(quit_item, "activate", G_CALLBACK(on_tray_quit_clicked),
                   self);
  gtk_menu_shell_append(GTK_MENU_SHELL(menu), quit_item);

  gtk_widget_show_all(menu);
  app_indicator_set_menu(self->tray_indicator, GTK_MENU(menu));
}

static void on_tray_method_call(FlMethodChannel* channel,
                                FlMethodCall* method_call,
                                gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  const gchar* method = fl_method_call_get_name(method_call);
  FlValue* args = fl_method_call_get_args(method_call);

  if (strcmp(method, "setCloseToTray") == 0) {
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_BOOL) {
      self->close_to_tray = fl_value_get_bool(args) ? TRUE : FALSE;
    }
    fl_method_call_respond_success(method_call, nullptr, nullptr);
  } else if (strcmp(method, "updateTrayStatus") == 0) {
    if (self->tray_status_item != nullptr && args != nullptr &&
        fl_value_get_type(args) == FL_VALUE_TYPE_STRING) {
      const gchar* text = fl_value_get_string(args);
      gtk_menu_item_set_label(GTK_MENU_ITEM(self->tray_status_item), text);
    }
    fl_method_call_respond_success(method_call, nullptr, nullptr);
  } else if (strcmp(method, "showWindow") == 0) {
    show_and_present_window(self);
    fl_method_call_respond_success(method_call, nullptr, nullptr);
  } else if (strcmp(method, "quitApp") == 0) {
    self->force_quit = TRUE;
    fl_method_call_respond_success(method_call, nullptr, nullptr);
    g_application_quit(G_APPLICATION(self));
  } else {
    fl_method_call_respond_not_implemented(method_call, nullptr);
  }
}

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  if (!self->start_minimized) {
    gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
  }
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  // Single-instance behavior: if already created (e.g. hidden in tray), show it!
  if (self->window != nullptr) {
    show_and_present_window(self);
    return;
  }

  self->close_to_tray = TRUE;
  self->force_quit = FALSE;
  self->start_minimized = FALSE;
  if (self->dart_entrypoint_arguments != nullptr) {
    for (int i = 0; self->dart_entrypoint_arguments[i] != nullptr; i++) {
      if (strcmp(self->dart_entrypoint_arguments[i], "--minimized") == 0) {
        self->start_minimized = TRUE;
      }
    }
  }

  // Prefer dark GTK theme so window titlebar and file dialogs match NetRadar
  GtkSettings* gtk_settings = gtk_settings_get_default();
  if (gtk_settings != nullptr) {
    g_object_set(gtk_settings, "gtk-application-prefer-dark-theme", TRUE,
                 nullptr);
  }

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  self->window = window;
  gtk_window_set_default_size(window, 1380, 860);

  // Dark HeaderBar matching AppTheme.surface (#0E1624) & border (#23324A)
  GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
  gtk_widget_show(GTK_WIDGET(header_bar));
  gtk_header_bar_set_title(header_bar, "NetRadar");
  gtk_header_bar_set_subtitle(header_bar, "Monitor de Red Local");
  gtk_header_bar_set_show_close_button(header_bar, TRUE);
  gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));

  GtkCssProvider* css_provider = gtk_css_provider_new();
  gtk_css_provider_load_from_data(
      css_provider,
      "headerbar {"
      "  background-color: #0E1624;"
      "  background-image: none;"
      "  color: #F1F5F9;"
      "  border-bottom: 1px solid #23324A;"
      "  box-shadow: none;"
      "}"
      "headerbar:backdrop {"
      "  background-color: #0A101B;"
      "  color: #94A3B8;"
      "}"
      "headerbar .title { color: #F1F5F9; font-weight: bold; }"
      "headerbar .subtitle { color: #94A3B8; font-size: 11px; }"
      "headerbar button.titlebutton { color: #CBD5E1; }",
      -1, nullptr);
  gtk_style_context_add_provider_for_screen(
      gdk_screen_get_default(), GTK_STYLE_PROVIDER(css_provider),
      GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);
  g_object_unref(css_provider);

  gtk_window_set_title(window, "NetRadar — Monitor de Red Local");

  // Load bundled application icon & set up Ubuntu top-bar tray icon
  std::string exe_dir = get_executable_dir();
  std::string data_dir = exe_dir.empty() ? "" : (exe_dir + "/data");
  if (!data_dir.empty()) {
    std::string icon_path = data_dir + "/app_icon.png";
    gtk_window_set_icon_from_file(window, icon_path.c_str(), nullptr);
  }
  setup_system_tray(self, data_dir);

  // Intercept window close (X) to hide to system tray instead of exiting
  g_signal_connect(window, "delete-event", G_CALLBACK(on_window_delete_event),
                   self);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  self->view = view;
  GdkRGBA background_color;
  gdk_rgba_parse(&background_color, "#070C14");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  // Register Flutter MethodChannel for tray <-> Dart communication
  FlEngine* engine = fl_view_get_engine(view);
  FlBinaryMessenger* messenger = fl_engine_get_binary_messenger(engine);
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->tray_channel = fl_method_channel_new(
      messenger, "com.netradar.tray", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      self->tray_channel, on_tray_method_call, self, nullptr);

  if (!self->start_minimized) {
    gtk_widget_grab_focus(GTK_WIDGET(view));
  }
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

static void my_application_startup(GApplication* application) {
  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

static void my_application_shutdown(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  g_clear_object(&self->tray_channel);
  g_clear_object(&self->tray_indicator);
  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  g_set_prgname(APPLICATION_ID);

  // Single-instance application: launching NetRadar again wakes the existing
  // background window instead of opening a duplicate process.
  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_DEFAULT_FLAGS, nullptr));
}
