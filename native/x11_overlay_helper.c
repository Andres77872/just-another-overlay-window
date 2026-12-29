#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <X11/Xlib.h>
#include <X11/Xatom.h>
#include <X11/Xutil.h>

#if __has_include(<X11/extensions/shape.h>)
#include <X11/extensions/shape.h>
#define HAS_XSHAPE 1
#else
#define HAS_XSHAPE 0
#endif

static void send_wm_state(Display *dpy, Window root, Window win, long action, const char *a1, const char *a2) {
    Atom wm_state = XInternAtom(dpy, "_NET_WM_STATE", False);
    XEvent ev;
    memset(&ev, 0, sizeof(ev));
    ev.xclient.type = ClientMessage;
    ev.xclient.serial = 0;
    ev.xclient.send_event = True;
    ev.xclient.display = dpy;
    ev.xclient.window = win;
    ev.xclient.message_type = wm_state;
    ev.xclient.format = 32;
    ev.xclient.data.l[0] = action; /* 1 = _NET_WM_STATE_ADD, 0 = REMOVE */
    ev.xclient.data.l[1] = (long)XInternAtom(dpy, a1, False);
    ev.xclient.data.l[2] = a2 ? (long)XInternAtom(dpy, a2, False) : 0;
    ev.xclient.data.l[3] = 1; /* normal application source indication */
    XSendEvent(dpy, root, False, SubstructureRedirectMask | SubstructureNotifyMask, &ev);
}

static void send_all_desktops(Display *dpy, Window root, Window win) {
    Atom wm_desktop = XInternAtom(dpy, "_NET_WM_DESKTOP", False);
    XEvent ev;
    memset(&ev, 0, sizeof(ev));
    ev.xclient.type = ClientMessage;
    ev.xclient.send_event = True;
    ev.xclient.display = dpy;
    ev.xclient.window = win;
    ev.xclient.message_type = wm_desktop;
    ev.xclient.format = 32;
    ev.xclient.data.l[0] = 0xFFFFFFFFL;
    ev.xclient.data.l[1] = 1;
    XSendEvent(dpy, root, False, SubstructureRedirectMask | SubstructureNotifyMask, &ev);
}

int main(int argc, char **argv) {
    if (argc < 3) {
        fprintf(stderr, "Usage: %s <window_id> [--setup] [--ghost 0|1] [--passive-focus 0|1]\n", argv[0]);
        return 1;
    }

    unsigned long raw_id = strtoul(argv[1], NULL, 0);
    if (raw_id == 0) {
        fprintf(stderr, "Invalid X11 window ID: %s\n", argv[1]);
        return 1;
    }

    Display *dpy = XOpenDisplay(NULL);
    if (!dpy) {
        fprintf(stderr, "Cannot open X11 display\n");
        return 1;
    }

    Window root = DefaultRootWindow(dpy);
    Window win = (Window)raw_id;

    for (int i = 2; i < argc; i++) {
        if (strcmp(argv[i], "--setup") == 0) {
            /* GNOME Mutter 50.1 verified EWMH overlay state */
            send_wm_state(dpy, root, win, 1, "_NET_WM_STATE_ABOVE", "_NET_WM_STATE_STICKY");
            send_wm_state(dpy, root, win, 1, "_NET_WM_STATE_SKIP_TASKBAR", "_NET_WM_STATE_SKIP_PAGER");
            send_all_desktops(dpy, root, win);
        } else if (strcmp(argv[i], "--passive-focus") == 0 && i + 1 < argc) {
            int passive = atoi(argv[++i]);
            XWMHints *hints = XGetWMHints(dpy, win);
            if (!hints) {
                hints = XAllocWMHints();
            }
            if (hints) {
                hints->flags |= InputHint;
                hints->input = passive ? False : True;
                XSetWMHints(dpy, win, hints);
                XFree(hints);
            }
        } else if (strcmp(argv[i], "--ghost") == 0 && i + 1 < argc) {
            int ghost = atoi(argv[++i]);
#if HAS_XSHAPE
            if (ghost) {
                /* Empty ShapeInput region -> 100% click-through everywhere in window */
                XShapeCombineRectangles(dpy, win, ShapeInput, 0, 0, NULL, 0, ShapeSet, YXBanded);
            } else {
                /* Restore full window input mask so Godot's polygon passthrough can shape it */
                XShapeCombineMask(dpy, win, ShapeInput, 0, 0, None, ShapeSet);
            }
#else
            (void)ghost;
#endif
        }
    }

    XSync(dpy, False);
    XCloseDisplay(dpy);
    return 0;
}
