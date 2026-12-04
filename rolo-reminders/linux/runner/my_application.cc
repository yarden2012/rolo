#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif
#ifdef GDK_WINDOWING_WAYLAND
#include <gdk/gdkwayland.h>
#endif

#include <cstring>

#include "flutter/generated_plugin_registrant.h"

// Rolo runs once per desktop session. Starting it again (from the app
// launcher, a keyboard shortcut or a terminal) hands the new command line to
// the running copy, which then shows its window, opens the quick-timer box or
// starts a timer. Closing the window only hides it, so reminders, timers and
// paired phones keep working.

namespace {

constexpr int kDefaultWidth = 920;
constexpr int kDefaultHeight = 680;
constexpr int kMinWidth = 360;
constexpr int kMinHeight = 360;
constexpr int kPopupWidth = 400;
constexpr int kPopupHeight = 400;
constexpr char kTitle[] = "Rolo Reminders";
constexpr char kChannel[] = "rolo/desktop";

constexpr char kHelp[] =
    "Usage: rolo-reminders [OPTION...]\n"
    "\n"
    "Reminders, timers and alarms. If the app is already running, the\n"
    "command goes to the running copy.\n"
    "\n"
    "  --background        Start hidden, in the background (used at login)\n"
    "  --quick-timer       Open the small \"How many minutes?\" box\n"
    "  --timer LENGTH      Start a timer now, like --timer 25 or --timer 1h30m\n"
    "  --label TEXT        Name the timer started with --timer\n"
    "  --remind TEXT       Add a reminder, like --remind \"stretch in 20 min\"\n"
    "  --quit              Stop the running copy\n"
    "  -h, --help          Show this help\n"
    "  --version           Show the version\n";

// Options that start Rolo without showing its main window.
bool StartsHidden(gchar** args) {
  for (gchar** a = args; a != nullptr && *a != nullptr; a++) {
    const gchar* arg = *a;
    if (g_str_equal(arg, "--background") || g_str_equal(arg, "--hidden") ||
        g_str_equal(arg, "--quick-timer") || g_str_equal(arg, "--quit") ||
        g_str_equal(arg, "--timer") || g_str_has_prefix(arg, "--timer=") ||
        g_str_equal(arg, "--remind") || g_str_has_prefix(arg, "--remind=")) {
      return true;
    }
  }
  return false;
}

bool HasArg(gchar** args, const gchar* name) {
  for (gchar** a = args; a != nullptr && *a != nullptr; a++) {
    if (g_str_equal(*a, name)) return true;
  }
  return false;
}

}  // namespace

struct _MyApplication {
  GtkApplication parent_instance;

  GtkWindow* window;
  FlView* view;
  FlMethodChannel* channel;

  // Command lines that arrived before the Dart side was listening.
  GPtrArray* pending;

  gboolean dart_ready;
  gboolean first_frame;
  gboolean start_hidden;
  gboolean show_after_first_frame;
  gchar* pending_token;

  gboolean hide_on_close;
  gboolean popup;
  gboolean was_maximized;
  gint normal_width;
  gint normal_height;

  // X11 only: where the normal window was before it became the popup.
  gboolean shown_normally;
  gboolean restore_position;
  gint normal_x;
  gint normal_y;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Lets the desktop give Rolo focus: a token from the shortcut portal or the
// launching app (Wayland), or a fresh timestamp from the X server (X11).
static void use_activation_token(MyApplication* self, const gchar* token) {
  GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(self->window));
  if (token == nullptr || *token == '\0') return;
#ifdef GDK_WINDOWING_WAYLAND
  if (GDK_IS_WAYLAND_DISPLAY(display)) {
    gdk_wayland_display_set_startup_notification_id(display, token);
    return;
  }
#endif
#ifdef GDK_WINDOWING_X11
  if (GDK_IS_X11_DISPLAY(display)) {
    gtk_window_set_startup_id(self->window, token);
    return;
  }
#endif
  (void)display;
}

// On X11, centres the window on the screen the pointer is on, a little
// above the middle. (Wayland compositors place windows themselves.)
static void center_window(MyApplication* self, gint width, gint height) {
#ifdef GDK_WINDOWING_X11
  GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(self->window));
  if (!GDK_IS_X11_DISPLAY(display)) return;
  GdkMonitor* monitor = nullptr;
  GdkSeat* seat = gdk_display_get_default_seat(display);
  GdkDevice* pointer = seat != nullptr ? gdk_seat_get_pointer(seat) : nullptr;
  if (pointer != nullptr) {
    gint x = 0;
    gint y = 0;
    gdk_device_get_position(pointer, nullptr, &x, &y);
    monitor = gdk_display_get_monitor_at_point(display, x, y);
  }
  if (monitor == nullptr) monitor = gdk_display_get_primary_monitor(display);
  if (monitor == nullptr) return;
  GdkRectangle area;
  gdk_monitor_get_workarea(monitor, &area);
  gtk_window_move(self->window, area.x + MAX(0, (area.width - width) / 2),
                  area.y + MAX(0, (area.height - height) / 3));
#else
  (void)self;
  (void)width;
  (void)height;
#endif
}

static gboolean is_x11(MyApplication* self) {
#ifdef GDK_WINDOWING_X11
  return GDK_IS_X11_DISPLAY(gtk_widget_get_display(GTK_WIDGET(self->window)));
#else
  (void)self;
  return FALSE;
#endif
}

static void present_window(MyApplication* self, const gchar* token) {
  if (self->window == nullptr) return;
  if (!self->first_frame) {
    // Showing now would flash an empty window; show on the first frame.
    self->show_after_first_frame = TRUE;
    g_free(self->pending_token);
    self->pending_token = g_strdup(token);
    return;
  }
  use_activation_token(self, token);
  const gboolean was_visible = gtk_widget_get_visible(GTK_WIDGET(self->window));
  if (self->popup && !was_visible) {
    center_window(self, kPopupWidth, kPopupHeight);
  }
  if (!self->popup) self->shown_normally = TRUE;
  gtk_widget_show(GTK_WIDGET(self->window));
  guint32 time = GDK_CURRENT_TIME;
#ifdef GDK_WINDOWING_X11
  GdkWindow* gdk_window = gtk_widget_get_window(GTK_WIDGET(self->window));
  if ((token == nullptr || *token == '\0') && gdk_window != nullptr &&
      GDK_IS_X11_WINDOW(gdk_window)) {
    time = gdk_x11_get_server_time(gdk_window);
  }
#endif
  gtk_window_present_with_time(self->window, time);
  gtk_widget_grab_focus(GTK_WIDGET(self->view));
}

static void hide_window(MyApplication* self) {
  if (self->window == nullptr) return;
  self->show_after_first_frame = FALSE;
  gtk_widget_hide(GTK_WIDGET(self->window));
}

// Switches between the normal window and the small, always-on-top
// quick-timer box.
static void set_popup(MyApplication* self, gboolean popup, const gchar* title) {
  GtkWindow* window = self->window;
  if (window == nullptr) return;
  if (title != nullptr) gtk_window_set_title(window, title);
  if (popup == self->popup) return;
  self->popup = popup;
  if (popup) {
    self->was_maximized = gtk_window_is_maximized(window);
    if (self->was_maximized) gtk_window_unmaximize(window);
    gtk_window_get_size(window, &self->normal_width, &self->normal_height);
    self->restore_position = self->shown_normally && is_x11(self);
    if (self->restore_position) {
      gtk_window_get_position(window, &self->normal_x, &self->normal_y);
    }
    gtk_window_set_keep_above(window, TRUE);
    gtk_window_set_skip_taskbar_hint(window, TRUE);
    gtk_window_resize(window, kPopupWidth, kPopupHeight);
  } else {
    gtk_window_set_keep_above(window, FALSE);
    gtk_window_set_skip_taskbar_hint(window, FALSE);
    if (self->normal_width > 0 && self->normal_height > 0) {
      gtk_window_resize(window, self->normal_width, self->normal_height);
    }
    if (self->restore_position) {
      gtk_window_move(window, self->normal_x, self->normal_y);
    } else if (is_x11(self)) {
      center_window(self, self->normal_width > 0 ? self->normal_width : kDefaultWidth,
                    self->normal_height > 0 ? self->normal_height : kDefaultHeight);
    }
    if (self->was_maximized) gtk_window_maximize(window);
    self->was_maximized = FALSE;
  }
}

static void send_command_line(MyApplication* self, gchar** args) {
  g_autoptr(FlValue) list = fl_value_new_list();
  for (gchar** a = args; a != nullptr && *a != nullptr; a++) {
    fl_value_append_take(list, fl_value_new_string(*a));
  }
  fl_method_channel_invoke_method(self->channel, "commandLine", list, nullptr,
                                  nullptr, nullptr);
}

// Hands a later launch's command line to the Dart side.
static void forward_command_line(MyApplication* self, gchar** args) {
  // A plain launch shows the window even if the Dart side is busy.
  if (!StartsHidden(args) && !self->popup) present_window(self, nullptr);
  if (self->dart_ready) {
    send_command_line(self, args);
  } else {
    g_ptr_array_add(self->pending, g_strdupv(args));
  }
}

static gboolean quit_cb(gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  if (self->window != nullptr) {
    gtk_widget_destroy(GTK_WIDGET(self->window));
    self->window = nullptr;
  }
  g_application_quit(G_APPLICATION(self));
  return G_SOURCE_REMOVE;
}

static const gchar* string_arg(FlValue* args, const gchar* key) {
  if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_MAP) {
    return nullptr;
  }
  FlValue* value = fl_value_lookup_string(args, key);
  if (value == nullptr || fl_value_get_type(value) != FL_VALUE_TYPE_STRING) {
    return nullptr;
  }
  return fl_value_get_string(value);
}

static gboolean bool_arg(FlValue* args, const gchar* key, gboolean fallback) {
  FlValue* value = args;
  if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
    value = fl_value_lookup_string(args, key);
  }
  if (value == nullptr || fl_value_get_type(value) != FL_VALUE_TYPE_BOOL) {
    return fallback;
  }
  return fl_value_get_bool(value);
}

static void method_call_cb(FlMethodChannel* channel, FlMethodCall* call,
                           gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  const gchar* method = fl_method_call_get_name(call);
  FlValue* args = fl_method_call_get_args(call);
  g_autoptr(FlMethodResponse) response = nullptr;

  if (strcmp(method, "ready") == 0) {
    self->dart_ready = TRUE;
    for (guint i = 0; i < self->pending->len; i++) {
      send_command_line(self,
                        static_cast<gchar**>(g_ptr_array_index(self->pending, i)));
    }
    g_ptr_array_set_size(self->pending, 0);
  } else if (strcmp(method, "show") == 0) {
    present_window(self, string_arg(args, "token"));
  } else if (strcmp(method, "hide") == 0) {
    hide_window(self);
  } else if (strcmp(method, "setPopup") == 0) {
    set_popup(self, bool_arg(args, "popup", FALSE), string_arg(args, "title"));
  } else if (strcmp(method, "setHideOnClose") == 0) {
    self->hide_on_close = bool_arg(args, "value", TRUE);
  } else if (strcmp(method, "isVisible") == 0) {
    const gboolean visible =
        self->window != nullptr &&
        (gtk_widget_get_visible(GTK_WIDGET(self->window)) ||
         self->show_after_first_frame);
    g_autoptr(FlValue) result = fl_value_new_bool(visible);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else if (strcmp(method, "quit") == 0) {
    g_idle_add(quit_cb, self);
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }

  if (response == nullptr) {
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  }
  g_autoptr(GError) error = nullptr;
  if (!fl_method_call_respond(call, response, &error)) {
    g_warning("rolo/desktop: could not respond to %s: %s", method,
              error->message);
  }
}

// Called when the first Flutter frame has been drawn.
static void first_frame_cb(MyApplication* self, FlView* view) {
  self->first_frame = TRUE;
  if (!self->start_hidden || self->show_after_first_frame) {
    g_autofree gchar* token = g_steal_pointer(&self->pending_token);
    self->show_after_first_frame = FALSE;
    present_window(self, token);
  }
}

// Closing the window hides it while Rolo keeps running in the background.
static gboolean delete_event_cb(GtkWidget* widget, GdkEvent* event,
                                gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  if (!self->hide_on_close && !self->popup) return FALSE;
  hide_window(self);
  if (self->dart_ready) {
    fl_method_channel_invoke_method(self->channel, "windowClosed", nullptr,
                                    nullptr, nullptr, nullptr);
  }
  return TRUE;
}

// The installed icon, or else the one inside the app bundle.
static void set_window_icon(GtkWindow* window) {
  if (gtk_icon_theme_has_icon(gtk_icon_theme_get_default(), APPLICATION_ID)) {
    gtk_window_set_icon_name(window, APPLICATION_ID);
    return;
  }
  g_autofree gchar* exe = g_file_read_link("/proc/self/exe", nullptr);
  if (exe == nullptr) return;
  g_autofree gchar* dir = g_path_get_dirname(exe);
  g_autofree gchar* png = g_build_filename(dir, "data", "flutter_assets",
                                           "assets", "icon", "rolo.png",
                                           nullptr);
  gtk_window_set_icon_from_file(window, png, nullptr);
}

static void create_window(MyApplication* self, gchar** dart_args) {
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(self)));
  self->window = window;
  gtk_window_set_title(window, kTitle);
  set_window_icon(window);
  gtk_window_set_default_size(window, kDefaultWidth, kDefaultHeight);
  gtk_widget_set_size_request(GTK_WIDGET(window), kMinWidth, kMinHeight);
  g_signal_connect(window, "delete-event", G_CALLBACK(delete_event_cb), self);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(project, dart_args);

  FlView* view = fl_view_new(project);
  self->view = view;
  GdkRGBA background_color;
  gdk_rgba_parse(&background_color, "#1b1b21");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)), kChannel,
      FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->channel, method_call_cb,
                                            self, nullptr);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::command_line. Runs in the first copy of Rolo, for
// its own command line and for every later launch.
static int my_application_command_line(GApplication* application,
                                       GApplicationCommandLine* command_line) {
  MyApplication* self = MY_APPLICATION(application);
  gint argc = 0;
  g_auto(GStrv) argv =
      g_application_command_line_get_arguments(command_line, &argc);
  gchar** args = argc > 0 ? argv + 1 : argv;

  if (self->window == nullptr) {
    self->start_hidden = StartsHidden(args);
    create_window(self, args);
  } else {
    forward_command_line(self, args);
  }
  return 0;
}

// Implements GApplication::activate (D-Bus activation, with no command line).
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  gchar* none[] = {nullptr};
  if (self->window == nullptr) {
    self->start_hidden = FALSE;
    create_window(self, none);
  } else {
    forward_command_line(self, none);
  }
}

// Implements GApplication::local_command_line. Answers --help and --version
// here, and --quit when Rolo isn't running, without starting anything.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  gchar** argv = *arguments;
  gchar** args = argv != nullptr && argv[0] != nullptr ? argv + 1 : argv;
  if (HasArg(args, "--help") || HasArg(args, "-h")) {
    g_print("%s", kHelp);
    *exit_status = 0;
    return TRUE;
  }
  if (HasArg(args, "--version")) {
    g_print("%s %s\n", kTitle, APP_VERSION);
    *exit_status = 0;
    return TRUE;
  }
  if (HasArg(args, "--quit")) {
    g_autoptr(GError) error = nullptr;
    if (!g_application_register(application, nullptr, &error)) {
      g_printerr("rolo-reminders: %s\n", error->message);
      *exit_status = 1;
      return TRUE;
    }
    if (!g_application_get_is_remote(application)) {
      g_print("Rolo Reminders is not running.\n");
      *exit_status = 0;
      return TRUE;
    }
  }
  return G_APPLICATION_CLASS(my_application_parent_class)
      ->local_command_line(application, arguments, exit_status);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_object(&self->channel);
  g_clear_pointer(&self->pending, g_ptr_array_unref);
  g_clear_pointer(&self->pending_token, g_free);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->command_line = my_application_command_line;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {
  self->pending = g_ptr_array_new_with_free_func(
      reinterpret_cast<GDestroyNotify>(g_strfreev));
  self->hide_on_close = TRUE;
}

MyApplication* my_application_new() {
  // The program name is the application ID, so that desktops match the
  // window to its .desktop file and icon.
  g_set_prgname(APPLICATION_ID);
  g_set_application_name(kTitle);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_HANDLES_COMMAND_LINE,
                                     nullptr));
}
