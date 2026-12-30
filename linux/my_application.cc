#include "my_application.h"

#include <flutter_linux/flutter_linux.h>

#include <cstring>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif
#ifdef GDK_WINDOWING_WAYLAND
#include <gdk/gdkwayland.h>
#endif

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  // s-comm: the one window, shown again when s-comm is launched while it
  // runs in the tray.
  GtkWindow* window;
  // s-comm: "Copy image" (lib/s_comm/copy_image.dart).
  FlMethodChannel* clipboard_channel;
};

// s-comm: puts a picture on the clipboard. The pasteboard plugin can only
// read pictures on Linux, so s-comm sends the PNG here.
static void s_comm_clipboard_call(FlMethodChannel* channel,
                                  FlMethodCall* method_call,
                                  gpointer user_data) {
  if (g_strcmp0(fl_method_call_get_name(method_call), "writeImage") != 0) {
    fl_method_call_respond_not_implemented(method_call, nullptr);
    return;
  }
  FlValue* args = fl_method_call_get_args(method_call);
  if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_UINT8_LIST) {
    fl_method_call_respond_error(method_call, "bad_args", "Expected bytes",
                                 nullptr, nullptr);
    return;
  }
  GdkPixbufLoader* loader = gdk_pixbuf_loader_new();
  g_autoptr(GError) error = nullptr;
  gboolean written = gdk_pixbuf_loader_write(
      loader, fl_value_get_uint8_list(args), fl_value_get_length(args), &error);
  // Closed either way: a loader that isn't closed complains when it's freed.
  gboolean ok = gdk_pixbuf_loader_close(loader, written ? &error : nullptr) &&
                written;
  GdkPixbuf* pixbuf = ok ? gdk_pixbuf_loader_get_pixbuf(loader) : nullptr;
  if (pixbuf == nullptr) {
    fl_method_call_respond_error(
        method_call, "bad_image",
        error != nullptr ? error->message : "Unable to read the picture",
        nullptr, nullptr);
  } else {
    gtk_clipboard_set_image(gtk_clipboard_get(GDK_SELECTION_CLIPBOARD), pixbuf);
    fl_method_call_respond_success(method_call, nullptr, nullptr);
  }
  g_object_unref(loader);
}

// s-comm: started with --background: running, with no window shown.
static gboolean s_comm_in_background(char** arguments) {
  for (char** a = arguments; a != nullptr && *a != nullptr; a++) {
    if (g_strcmp0(*a, "--background") == 0) return TRUE;
  }
  return FALSE;
}

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  // s-comm: one s-comm at a time. Launching it again (also from the tray's
  // background) shows the window it already has.
  if (self->window != nullptr) {
    gtk_window_present(self->window);
    return;
  }
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  self->window = window;

  // Use a header bar when running in GNOME as this is the common style used
  // by applications and is the setup most users will be using (e.g. Ubuntu
  // desktop).
  // If running on X and not using GNOME then just use a traditional title bar
  // in case the window manager does more exotic layout, e.g. tiling.
  // If running on Wayland assume the header bar will work (may need changing
  // if future cases occur).
  gboolean use_header_bar = TRUE;
  // Lines added to the template start
  // Please re-add these lines after updating the linux build files
  // If the user explicitly requests to disable the header bar, switch back to 
  // using a traditional title bar
  const gchar* gtk_csd_env = g_getenv("GTK_CSD");
  if (gtk_csd_env != nullptr && g_strcmp0(gtk_csd_env, "1") != 0)
    use_header_bar = FALSE;
  // Lines added to the template end
  // s-comm: on Wayland, only desktops whose own apps draw their title bars
  // (GNOME and its relatives) get the header bar. KDE draws one itself. A
  // tiling compositor (Jay, sway, Hyprland, niri, ...) gets a window with no
  // title bar of ours at all: GTK 3 would otherwise draw its own frame there,
  // because it only knows KDE's way of asking for server-side ones.
  // S_COMM_TITLE_BAR=1 keeps the header bar anywhere, =0 drops it anywhere.
  gboolean undecorated = FALSE;
#ifdef GDK_WINDOWING_WAYLAND
  GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(window));
  if (GDK_IS_WAYLAND_DISPLAY(display)) {
    if (gdk_wayland_display_prefers_ssd(display)) {
      use_header_bar = FALSE;
    } else {
      const gchar* desktop = g_getenv("XDG_CURRENT_DESKTOP");
      g_autofree gchar* lower =
          g_ascii_strdown(desktop != nullptr ? desktop : "", -1);
      const gchar* csd_desktops[] = {"gnome", "unity",  "pantheon", "budgie",
                                     "cinnamon", "xfce", "mate",   "cosmic",
                                     "deepin", "lxqt", nullptr};
      gboolean csd_desktop = FALSE;
      for (const gchar** d = csd_desktops; *d != nullptr; d++) {
        if (strstr(lower, *d) != nullptr) csd_desktop = TRUE;
      }
      if (!csd_desktop) {
        use_header_bar = FALSE;
        undecorated = TRUE;
      }
    }
  }
#endif
  const gchar* title_bar_env = g_getenv("S_COMM_TITLE_BAR");
  if (g_strcmp0(title_bar_env, "1") == 0) {
    use_header_bar = TRUE;
    undecorated = FALSE;
  } else if (g_strcmp0(title_bar_env, "0") == 0) {
    use_header_bar = FALSE;
    undecorated = TRUE;
  }
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
      // Lines added to the template start
      // Please re-add these lines after updating the linux build files
      // Disable libhandy here, otherwise the close button disappears on KDE X11
      g_setenv("GTK_CSD", "0", TRUE);
      // Lines added to the template end
    }
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, "s-comm");
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, "s-comm");
    // s-comm: with no header bar of ours, the handy_window plugin
    // (registered below) would give the titled window its own libhandy
    // title bar anyway. It leaves the window alone when GTK_CSD isn't 1.
    // This matters where the compositor says it draws title bars (KDE's
    // protocol, which Jay speaks too) but may be set not to, as Jay's
    // show-titles = false.
    g_setenv("GTK_CSD", "0", TRUE);
    if (undecorated) gtk_window_set_decorated(window, FALSE);
  }

  gtk_window_set_default_size(window, 864, 720);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  // s-comm: see s_comm_clipboard_call.
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->clipboard_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "top.ws42.scomm/clipboard", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      self->clipboard_channel, s_comm_clipboard_call, nullptr, nullptr);

  // s-comm: --background starts s-comm in the tray, with the window
  // realized (so the app runs and notifies) but not shown.
  if (s_comm_in_background(self->dart_entrypoint_arguments)) {
    gtk_widget_realize(GTK_WIDGET(window));
  } else {
    gtk_widget_show(GTK_WIDGET(window));
  }
  gtk_widget_show(GTK_WIDGET(view));
  gtk_widget_realize(GTK_WIDGET(view));
  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application, gchar*** arguments, int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
     g_warning("Failed to register: %s", error->message);
     *exit_status = 1;
     return TRUE;
  }

  // s-comm: s-comm is already running: a plain launch shows its window, a
  // --background one leaves it as it is.
  if (g_application_get_is_remote(application) &&
      s_comm_in_background(self->dart_entrypoint_arguments)) {
    *exit_status = 0;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  //MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  //MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  g_clear_object(&self->clipboard_channel);  // s-comm
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line = my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID,
                                     // s-comm: unique (see activate).
                                     "flags", G_APPLICATION_DEFAULT_FLAGS,
                                     nullptr));
}
