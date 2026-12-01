#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include <cstring>

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  FlMethodChannel* window_channel;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Smallest app area: a square just big enough for the timer ring. It
// grows to the title bar's own minimum width, so it stays square.
static int min_side = 160;

// The window's size and position are kept in a small file of their own,
// read before the window is shown so it opens where it was closed.
static gchar* window_state_path() {
  return g_build_filename(g_get_user_data_dir(), APPLICATION_ID, "window.ini",
                          nullptr);
}

// The app was called Randoro before. On first start under the new name,
// copy the old data (timers, settings, window size) across.
static void migrate_old_data() {
  // Dev builds start with data of their own.
  if (strcmp(APPLICATION_ID, "com.brucewayne.pomodice") != 0) return;
  g_autofree gchar* dir =
      g_build_filename(g_get_user_data_dir(), APPLICATION_ID, nullptr);
  g_autofree gchar* old_dir = g_build_filename(
      g_get_user_data_dir(), "com.brucewayne.randoro", nullptr);
  if (g_file_test(dir, G_FILE_TEST_EXISTS) ||
      !g_file_test(old_dir, G_FILE_TEST_IS_DIR)) {
    return;
  }
  g_mkdir_with_parents(dir, 0700);
  const char* names[] = {"shared_preferences.json", "window.ini"};
  for (const char* name : names) {
    g_autofree gchar* from = g_build_filename(old_dir, name, nullptr);
    g_autofree gchar* to = g_build_filename(dir, name, nullptr);
    g_autoptr(GFile) src = g_file_new_for_path(from);
    g_autoptr(GFile) dst = g_file_new_for_path(to);
    g_file_copy(src, dst, G_FILE_COPY_NONE, nullptr, nullptr, nullptr,
                nullptr);
  }
}

static void restore_window_state(GtkWindow* window) {
  g_autofree gchar* path = window_state_path();
  g_autoptr(GKeyFile) file = g_key_file_new();
  if (!g_key_file_load_from_file(file, path, G_KEY_FILE_NONE, nullptr)) {
    gtk_window_set_default_size(window, 1280, 720);
    gtk_window_set_position(window, GTK_WIN_POS_CENTER);
    return;
  }
  gint w = g_key_file_get_integer(file, "window", "width", nullptr);
  // (Sizes below the minimum fall back to the default.)
  gint h = g_key_file_get_integer(file, "window", "height", nullptr);
  gtk_window_set_default_size(window, w >= min_side ? w : 1280,
                              h >= min_side ? h : 720);
  if (g_key_file_has_key(file, "window", "x", nullptr)) {
    gtk_window_move(window, g_key_file_get_integer(file, "window", "x", nullptr),
                    g_key_file_get_integer(file, "window", "y", nullptr));
  }
  if (g_key_file_get_boolean(file, "window", "maximized", nullptr)) {
    gtk_window_maximize(window);
  }
}

// On close: remember the size and position (the last normal ones when
// maximized, so un-maximizing later still looks right).
static gboolean save_window_state(GtkWidget* widget, GdkEvent*, gpointer) {
  GtkWindow* window = GTK_WINDOW(widget);
  g_autofree gchar* path = window_state_path();
  g_autoptr(GKeyFile) file = g_key_file_new();
  g_key_file_load_from_file(file, path, G_KEY_FILE_NONE, nullptr);
  gboolean maximized = gtk_window_is_maximized(window);
  g_key_file_set_boolean(file, "window", "maximized", maximized);
  if (!maximized) {
    gint x, y, w, h;
    gtk_window_get_position(window, &x, &y);
    gtk_window_get_size(window, &w, &h);
    g_key_file_set_integer(file, "window", "x", x);
    g_key_file_set_integer(file, "window", "y", y);
    g_key_file_set_integer(file, "window", "width", w);
    g_key_file_set_integer(file, "window", "height", h);
  }
  g_autofree gchar* dir = g_path_get_dirname(path);
  g_mkdir_with_parents(dir, 0700);
  g_key_file_save_to_file(file, path, nullptr);
  return FALSE;  // carry on closing
}

// "pomodice/window" channel. present: bring the window forward, using the
// notification's activation token or else the X server's current time, so
// GNOME gives it focus instead of only saying "Pomodice is ready".
static void window_method_cb(FlMethodChannel* channel, FlMethodCall* call,
                             gpointer user_data) {
  GtkWindow* window = GTK_WINDOW(user_data);
  g_autoptr(FlMethodResponse) response = nullptr;
  if (strcmp(fl_method_call_get_name(call), "present") == 0) {
    // A notification's activation token, when there is one, is what the
    // desktop accepts as "the user asked for this window".
    FlValue* args = fl_method_call_get_args(call);
    FlValue* token = args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP
                         ? fl_value_lookup_string(args, "token")
                         : nullptr;
    if (token != nullptr && fl_value_get_type(token) == FL_VALUE_TYPE_STRING) {
      gtk_window_set_startup_id(window, fl_value_get_string(token));
    }
    gtk_window_deiconify(window);
    guint32 time = GDK_CURRENT_TIME;
#ifdef GDK_WINDOWING_X11
    GdkWindow* gdk_window = gtk_widget_get_window(GTK_WIDGET(window));
    if (gdk_window != nullptr && GDK_IS_X11_WINDOW(gdk_window)) {
      time = gdk_x11_get_server_time(gdk_window);
    }
#endif
    gtk_window_present_with_time(window, time);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(call, response, nullptr);
}

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));

  // Use a header bar when running in GNOME as this is the common style used
  // by applications and is the setup most users will be using (e.g. Ubuntu
  // desktop).
  // If running on X and not using GNOME then just use a traditional title bar
  // in case the window manager does more exotic layout, e.g. tiling.
  // If running on Wayland assume the header bar will work (may need changing
  // if future cases occur).
  gboolean use_header_bar = TRUE;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, APPLICATION_NAME);
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, APPLICATION_NAME);
  }

  if (use_header_bar) {
    GtkWidget* bar = gtk_window_get_titlebar(window);
    gint bar_min = 0;
    gtk_widget_get_preferred_width(bar, &bar_min, nullptr);
    min_side = MAX(min_side, bar_min);
  }

  migrate_old_data();
  restore_window_state(window);
  g_signal_connect(window, "delete-event", G_CALLBACK(save_window_state),
                   nullptr);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  // The minimum goes on the app area, not the window, so title bar and
  // shadows don't eat into it.
  gtk_widget_set_size_request(GTK_WIDGET(view), min_side, min_side);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->window_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "pomodice/window", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->window_channel,
                                            window_method_cb, window, nullptr);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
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

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  g_clear_object(&self->window_channel);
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
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}
