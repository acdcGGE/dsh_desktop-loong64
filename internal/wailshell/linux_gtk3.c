//go:build linux && gtk3

#include <gtk/gtk.h>
#include <webkit2/webkit2.h>

#include "_cgo_export.h"

static GtkCssProvider *shell_css_provider = NULL;

static void apply_shell_css(const char *css) {
    if (css == NULL || *css == '\0' || shell_css_provider != NULL) {
        return;
    }
    GdkScreen *screen = gdk_screen_get_default();
    if (screen == NULL) {
        return;
    }
    shell_css_provider = gtk_css_provider_new();
    GError *error = NULL;
    gtk_css_provider_load_from_data(shell_css_provider, css, -1, &error);
    if (error != NULL) {
        g_warning("dsh-mygo shell css: %s", error->message);
        g_error_free(error);
    }
    gtk_style_context_add_provider_for_screen(
        screen,
        GTK_STYLE_PROVIDER(shell_css_provider),
        GTK_STYLE_PROVIDER_PRIORITY_USER);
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

int dshLinuxInstallShell(GtkWindow *window, const char *css, int apply_palette) {
    if (apply_palette) {
        apply_shell_css(css);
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
    return 1;
}
