//go:build linux && gtk3

#include <gtk/gtk.h>
#include <webkit2/webkit2.h>

#include "_cgo_export.h"

static GtkCssProvider *shell_css_provider = NULL;
static char *shell_dark_css = NULL;
static char *shell_light_css = NULL;
static gboolean shell_palette_enabled = FALSE;
static gboolean shell_theme_applied = FALSE;
static gboolean shell_theme_dark = TRUE;

static void load_shell_css(const char *css) {
    if (css == NULL || *css == '\0') {
        return;
    }
    GdkScreen *screen = gdk_screen_get_default();
    if (screen == NULL) {
        return;
    }
    if (shell_css_provider == NULL) {
        shell_css_provider = gtk_css_provider_new();
        gtk_style_context_add_provider_for_screen(
            screen,
            GTK_STYLE_PROVIDER(shell_css_provider),
            GTK_STYLE_PROVIDER_PRIORITY_USER);
    }
    GError *error = NULL;
    gtk_css_provider_load_from_data(shell_css_provider, css, -1, &error);
    if (error != NULL) {
        g_warning("dsh-mygo shell css: %s", error->message);
        g_error_free(error);
    }
}

// apply_shell_theme switches the native chrome between the dark and light
// palette. The base GTK theme variant is switched together with the provider
// so widgets the palette does not cover (entries, scrollbars, file choosers)
// follow the same scheme. GTK_THEME must not be set for this to take effect;
// when the caller sets it, apply_palette is false and GTK keeps full control.
static void apply_shell_theme(gboolean dark, gboolean notify) {
    if (!shell_palette_enabled) {
        return;
    }
    if (shell_theme_applied && shell_theme_dark == dark) {
        return;
    }
    shell_theme_applied = TRUE;
    shell_theme_dark = dark;
    GtkSettings *settings = gtk_settings_get_default();
    if (settings != NULL) {
        g_object_set(settings,
                     "gtk-theme-name", "Adwaita",
                     "gtk-application-prefer-dark-theme", dark,
                     NULL);
    }
    load_shell_css(dark ? shell_dark_css : shell_light_css);
    if (notify) {
        dshLinuxThemeChanged((char *)(dark ? "dark" : "light"));
    }
}

static void open_uri(const char *uri) {
    if (uri == NULL) {
        return;
    }
    if (g_str_has_prefix(uri, "http://") || g_str_has_prefix(uri, "https://")) {
        dshLinuxOpenExternal((char *)uri);
    }
}

static gboolean destroy_popup_idle(gpointer data) {
    GtkWidget *popup = GTK_WIDGET(data);
    if (popup != NULL) {
        gtk_widget_destroy(popup);
    }
    return G_SOURCE_REMOVE;
}

// The preopened popup from window.open('about:blank') starts blank; its first
// real navigation is the authorization URL. Hand that URL to the system
// browser and drop the hidden view instead of loading it off-screen.
static gboolean popup_decide_policy(WebKitWebView *webview, WebKitPolicyDecision *decision,
                                    WebKitPolicyDecisionType type, gpointer user_data) {
    if (type != WEBKIT_POLICY_DECISION_TYPE_NAVIGATION_ACTION) {
        return FALSE;
    }
    WebKitNavigationAction *action =
        webkit_navigation_policy_decision_get_navigation_action(WEBKIT_NAVIGATION_POLICY_DECISION(decision));
    const char *uri = webkit_uri_request_get_uri(webkit_navigation_action_get_request(action));
    if (uri == NULL) {
        return FALSE;
    }
    if (g_str_has_prefix(uri, "http://") || g_str_has_prefix(uri, "https://")) {
        open_uri(uri);
        webkit_policy_decision_ignore(decision);
        g_idle_add(destroy_popup_idle, user_data != NULL ? user_data : webview);
        return TRUE;
    }
    return FALSE;
}

// WebKitGTK has no default handler for window.open(): without a "create"
// handler the requested window is never shown. Open http(s) targets in the
// system browser, and keep about:blank popups alive as a hidden related view
// so the page can navigate them to the URL it really wants.
static GtkWidget *main_create(WebKitWebView *webview, WebKitNavigationAction *action, gpointer user_data) {
    const char *uri = webkit_uri_request_get_uri(webkit_navigation_action_get_request(action));
    if (uri == NULL) {
        return NULL;
    }
    if (g_str_has_prefix(uri, "http://") || g_str_has_prefix(uri, "https://")) {
        open_uri(uri);
        return NULL;
    }
    if (g_str_has_prefix(uri, "about:blank")) {
        GtkWidget *popup = GTK_WIDGET(webkit_web_view_new_with_related_view(webview));
        g_signal_connect(popup, "decide-policy", G_CALLBACK(popup_decide_policy), popup);
        return popup;
    }
    return NULL;
}

// target="_blank" anchors arrive as a new-window policy decision on the main
// view; open them in the system browser and cancel the embedded window.
static gboolean main_decide_policy(WebKitWebView *webview, WebKitPolicyDecision *decision,
                                   WebKitPolicyDecisionType type, gpointer user_data) {
    if (type != WEBKIT_POLICY_DECISION_TYPE_NEW_WINDOW_ACTION) {
        return FALSE;
    }
    WebKitNavigationAction *action =
        webkit_navigation_policy_decision_get_navigation_action(WEBKIT_NAVIGATION_POLICY_DECISION(decision));
    const char *uri = webkit_uri_request_get_uri(webkit_navigation_action_get_request(action));
    if (uri == NULL) {
        return FALSE;
    }
    if (g_str_has_prefix(uri, "http://") || g_str_has_prefix(uri, "https://")) {
        open_uri(uri);
        webkit_policy_decision_ignore(decision);
        return TRUE;
    }
    return FALSE;
}

// The page reports its resolved scheme ("light" or "dark") from the bridge
// script whenever the Host theme changes.
static void shell_theme_message(WebKitUserContentManager *manager, WebKitJavascriptResult *result,
                                gpointer user_data) {
    if (result == NULL || !shell_palette_enabled) {
        return;
    }
    JSCValue *value = webkit_javascript_result_get_js_value(result);
    if (value == NULL || !jsc_value_is_string(value)) {
        return;
    }
    char *scheme = jsc_value_to_string(value);
    if (scheme != NULL) {
        if (g_strcmp0(scheme, "dark") == 0) {
            apply_shell_theme(TRUE, TRUE);
        } else if (g_strcmp0(scheme, "light") == 0) {
            apply_shell_theme(FALSE, TRUE);
        }
        g_free(scheme);
    }
}

// install_theme_bridge watches the Host's theme attributes through a user
// script plus one evaluation against the current document. Future navigations
// get the script from the content manager; the evaluation covers a document
// that finished loading before the shell attached.
static void install_theme_bridge(WebKitWebView *webview, const char *theme_js) {
    if (theme_js == NULL || *theme_js == '\0') {
        return;
    }
    WebKitUserContentManager *manager = webkit_web_view_get_user_content_manager(webview);
    if (manager == NULL) {
        return;
    }
    webkit_user_content_manager_register_script_message_handler(manager, "dshTheme");
    g_signal_connect(manager, "script-message-received::dshTheme",
                     G_CALLBACK(shell_theme_message), NULL);
    WebKitUserScript *script = webkit_user_script_new(
        theme_js,
        WEBKIT_USER_CONTENT_INJECT_TOP_FRAME,
        WEBKIT_USER_SCRIPT_INJECT_AT_DOCUMENT_END,
        NULL,
        NULL);
    webkit_user_content_manager_add_script(manager, script);
    webkit_user_script_unref(script);
    webkit_web_view_evaluate_javascript(webview, theme_js, -1, NULL, NULL, NULL, NULL, NULL);
}

static WebKitWebView *find_web_view(GtkWidget *widget) {
    if (widget == NULL) {
        return NULL;
    }
    if (WEBKIT_IS_WEB_VIEW(widget)) {
        return WEBKIT_WEB_VIEW(widget);
    }
    if (GTK_IS_CONTAINER(widget)) {
        GList *children = gtk_container_get_children(GTK_CONTAINER(widget));
        for (GList *item = children; item != NULL; item = item->next) {
            WebKitWebView *found = find_web_view(GTK_WIDGET(item->data));
            if (found != NULL) {
                g_list_free(children);
                return found;
            }
        }
        g_list_free(children);
    }
    return NULL;
}

int dshLinuxInstallShell(GtkWindow *window, const char *dark_css, const char *light_css,
                         const char *theme_js, int apply_palette) {
    if (apply_palette) {
        shell_palette_enabled = TRUE;
        g_free(shell_dark_css);
        shell_dark_css = g_strdup(dark_css);
        g_free(shell_light_css);
        shell_light_css = g_strdup(light_css);
        apply_shell_theme(TRUE, FALSE);
    }
    if (window == NULL) {
        return 0;
    }
    WebKitWebView *webview = find_web_view(GTK_WIDGET(window));
    if (webview == NULL) {
        return 0;
    }
    if (g_object_get_data(G_OBJECT(webview), "dsh-linux-shell-hooks") != NULL) {
        return 1;
    }
    g_object_set_data(G_OBJECT(webview), "dsh-linux-shell-hooks", GINT_TO_POINTER(1));
    g_signal_connect(webview, "create", G_CALLBACK(main_create), NULL);
    g_signal_connect(webview, "decide-policy", G_CALLBACK(main_decide_policy), NULL);
    if (apply_palette) {
        install_theme_bridge(webview, theme_js);
    }
    return 1;
}
