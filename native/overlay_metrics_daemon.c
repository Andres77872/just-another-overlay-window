#define _GNU_SOURCE
#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <signal.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/epoll.h>
#include <sys/file.h>
#include <sys/inotify.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>

#include <X11/Xlib.h>
#include <X11/extensions/XInput2.h>

#define MAX_EVDEV_FDS 64
#define MAX_CLIENTS   16
#define BITS_PER_LONG (sizeof(unsigned long) * 8)
#define NBITS(x)      ((((x) - 1) / BITS_PER_LONG) + 1)
#define TEST_BIT(bit, array) ((array[(bit) / BITS_PER_LONG] >> ((bit) % BITS_PER_LONG)) & 1UL)

static volatile sig_atomic_t g_running = 1;

static void handle_sig(int sig) {
    (void)sig;
    g_running = 0;
}

typedef struct {
    int fd;
    char path[300];
} EvdevSlot;

static EvdevSlot g_evdevs[MAX_EVDEV_FDS];
static int g_clients[MAX_CLIENTS];
static int g_epoll_fd = -1;
static int g_inotify_fd = -1;
static int g_server_fd = -1;

/* Strictly aggregate anonymous counters — NO key codes or timestamps stored */
static uint64_t g_keys_total = 0;
static uint64_t g_clicks_left = 0;
static uint64_t g_clicks_right = 0;
static uint64_t g_clicks_middle = 0;
static uint64_t g_clicks_extra = 0;
static uint64_t g_scroll_total = 0;
static uint32_t g_keys_held = 0;

/* Optional XWayland XI2 fallback when /dev/input/event* lacks read permissions */
static Display *g_x11_dpy = NULL;
static int g_x11_fd = -1;
static int g_xi_opcode = -1;
static uint8_t g_x11_held_bitmap[32]; /* Only used locally to filter X11 key autorepeat */

static bool str_contains_ci(const char *haystack, const char *needle) {
    if (!haystack || !needle) return false;
    size_t nlen = strlen(needle);
    for (const char *p = haystack; *p; p++) {
        size_t i = 0;
        while (i < nlen && p[i] && tolower((unsigned char)p[i]) == tolower((unsigned char)needle[i])) {
            i++;
        }
        if (i == nlen) return true;
    }
    return false;
}

static bool is_excluded_security_or_system_device(const struct input_id *id, const char *name) {
    /* Hardware security tokens (e.g., Yubico YubiKey OTP+FIDO+CCID = vendor 0x1050) MUST NEVER be opened */
    if (id->vendor == 0x1050) return true;
    if (str_contains_ci(name, "yubico") || str_contains_ci(name, "yubikey") ||
        str_contains_ci(name, "fido")   || str_contains_ci(name, "u2f") ||
        str_contains_ci(name, "security key")) {
        return true;
    }
    /* Non-typing system ACPI / audio jack devices */
    if (str_contains_ci(name, "power button") || str_contains_ci(name, "sleep button") ||
        str_contains_ci(name, "video bus")    || str_contains_ci(name, "hd-audio") ||
        str_contains_ci(name, "hda nvidia")   || str_contains_ci(name, "wmi hotkeys")) {
        return true;
    }
    return false;
}

static bool device_has_relevant_inputs(int fd) {
    unsigned long evbits[NBITS(EV_MAX)] = {0};
    if (ioctl(fd, EVIOCGBIT(0, sizeof(evbits)), evbits) < 0) return false;
    if (!TEST_BIT(EV_KEY, evbits)) return false;

    unsigned long keybits[NBITS(KEY_MAX)] = {0};
    if (ioctl(fd, EVIOCGBIT(EV_KEY, sizeof(keybits)), keybits) < 0) return false;

    /* Accept if it has mouse buttons or standard typing keys */
    if (TEST_BIT(BTN_LEFT, keybits) || TEST_BIT(BTN_RIGHT, keybits)) return true;
    if (TEST_BIT(KEY_A, keybits) && TEST_BIT(KEY_Z, keybits) && TEST_BIT(KEY_SPACE, keybits)) return true;
    return false;
}

static int active_evdev_count(void) {
    int c = 0;
    for (int i = 0; i < MAX_EVDEV_FDS; i++) {
        if (g_evdevs[i].fd >= 0) c++;
    }
    return c;
}

static const char *current_backend_name(void) {
    if (active_evdev_count() > 0) return "evdev_global";
    if (g_x11_dpy != NULL) return "xwayland_xi2";
    return "idle_no_backend";
}

static void close_client(int idx) {
    if (g_clients[idx] >= 0) {
        epoll_ctl(g_epoll_fd, EPOLL_CTL_DEL, g_clients[idx], NULL);
        close(g_clients[idx]);
        g_clients[idx] = -1;
    }
}

static void broadcast_line(const char *msg) {
    size_t len = strlen(msg);
    for (int i = 0; i < MAX_CLIENTS; i++) {
        if (g_clients[i] >= 0) {
            ssize_t n = send(g_clients[i], msg, len, MSG_NOSIGNAL | MSG_DONTWAIT);
            if (n < 0 && errno != EAGAIN && errno != EWOULDBLOCK) {
                close_client(i);
            }
        }
    }
}

static void send_welcome_snapshot(int cfd) {
    char buf[256];
    int n = snprintf(buf, sizeof(buf),
        "B %s\nT %llu %llu %llu %llu %llu %llu\n",
        current_backend_name(),
        (unsigned long long)g_keys_total,
        (unsigned long long)g_clicks_left,
        (unsigned long long)g_clicks_right,
        (unsigned long long)g_clicks_middle,
        (unsigned long long)g_clicks_extra,
        (unsigned long long)g_scroll_total);
    if (n > 0) {
        (void)send(cfd, buf, (size_t)n, MSG_NOSIGNAL | MSG_DONTWAIT);
    }
}

static bool already_opened_path(const char *path) {
    for (int i = 0; i < MAX_EVDEV_FDS; i++) {
        if (g_evdevs[i].fd >= 0 && strcmp(g_evdevs[i].path, path) == 0) {
            return true;
        }
    }
    return false;
}

static void try_open_evdev_node(const char *path) {
    if (already_opened_path(path)) return;

    int free_idx = -1;
    for (int i = 0; i < MAX_EVDEV_FDS; i++) {
        if (g_evdevs[i].fd < 0) {
            free_idx = i;
            break;
        }
    }
    if (free_idx < 0) return;

    int fd = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0) return;

    struct input_id id;
    memset(&id, 0, sizeof(id));
    char name[256] = {0};
    ioctl(fd, EVIOCGID, &id);
    ioctl(fd, EVIOCGNAME(sizeof(name) - 1), name);

    if (is_excluded_security_or_system_device(&id, name) || !device_has_relevant_inputs(fd)) {
        close(fd);
        return;
    }

    struct epoll_event ev;
    memset(&ev, 0, sizeof(ev));
    ev.events = EPOLLIN;
    ev.data.fd = fd;
    if (epoll_ctl(g_epoll_fd, EPOLL_CTL_ADD, fd, &ev) < 0) {
        close(fd);
        return;
    }

    g_evdevs[free_idx].fd = fd;
    snprintf(g_evdevs[free_idx].path, sizeof(g_evdevs[free_idx].path), "%s", path);
}

static void teardown_x11_fallback(void) {
    if (g_x11_dpy) {
        if (g_x11_fd >= 0) {
            epoll_ctl(g_epoll_fd, EPOLL_CTL_DEL, g_x11_fd, NULL);
            g_x11_fd = -1;
        }
        XCloseDisplay(g_x11_dpy);
        g_x11_dpy = NULL;
        memset(g_x11_held_bitmap, 0, sizeof(g_x11_held_bitmap));
    }
}

static void setup_x11_fallback_if_needed(void) {
    if (active_evdev_count() > 0) {
        if (g_x11_dpy) {
            teardown_x11_fallback();
            broadcast_line("B evdev_global\n");
        }
        return;
    }
    if (g_x11_dpy != NULL) return;

    const char *disp_env = getenv("DISPLAY");
    if (!disp_env || !*disp_env) return;

    Display *dpy = XOpenDisplay(NULL);
    if (!dpy) return;

    int event_base = 0, error_base = 0;
    if (!XQueryExtension(dpy, "XInputExtension", &g_xi_opcode, &event_base, &error_base)) {
        XCloseDisplay(dpy);
        return;
    }

    int major = 2, minor = 0;
    if (XIQueryVersion(dpy, &major, &minor) != Success) {
        XCloseDisplay(dpy);
        return;
    }

    unsigned char mask_bytes[XIMaskLen(XI_LASTEVENT)] = {0};
    XIEventMask evmask;
    evmask.deviceid = XIAllMasterDevices;
    evmask.mask_len = sizeof(mask_bytes);
    evmask.mask = mask_bytes;
    XISetMask(mask_bytes, XI_RawKeyPress);
    XISetMask(mask_bytes, XI_RawKeyRelease);
    XISetMask(mask_bytes, XI_RawButtonPress);
    XISetMask(mask_bytes, XI_RawButtonRelease);

    XISelectEvents(dpy, DefaultRootWindow(dpy), &evmask, 1);
    XFlush(dpy);

    int xfd = ConnectionNumber(dpy);
    struct epoll_event ev;
    memset(&ev, 0, sizeof(ev));
    ev.events = EPOLLIN;
    ev.data.fd = xfd;
    if (epoll_ctl(g_epoll_fd, EPOLL_CTL_ADD, xfd, &ev) < 0) {
        XCloseDisplay(dpy);
        return;
    }

    g_x11_dpy = dpy;
    g_x11_fd = xfd;
    broadcast_line("B xwayland_xi2\n");
}

static void scan_evdev_directory(void) {
    int prev_count = active_evdev_count();
    DIR *dir = opendir("/dev/input");
    if (!dir) {
        /* Virtual desktops can have XInput2 without an evdev directory. */
        setup_x11_fallback_if_needed();
        return;
    }

    struct dirent *ent;
    while ((ent = readdir(dir)) != NULL) {
        if (strncmp(ent->d_name, "event", 5) == 0 && isdigit((unsigned char)ent->d_name[5])) {
            char full[300];
            snprintf(full, sizeof(full), "/dev/input/%s", ent->d_name);
            try_open_evdev_node(full);
        }
    }
    closedir(dir);

    int now_count = active_evdev_count();
    if (prev_count == 0 && now_count > 0) {
        teardown_x11_fallback();
        broadcast_line("B evdev_global\n");
    } else if (now_count == 0) {
        setup_x11_fallback_if_needed();
    }
}

static void process_evdev_fd(int fd) {
    struct input_event ev;
    while (1) {
        ssize_t n = read(fd, &ev, sizeof(ev));
        if (n < 0) {
            if (errno == EAGAIN || errno == EWOULDBLOCK) break;
            /* Device unplugged */
            for (int i = 0; i < MAX_EVDEV_FDS; i++) {
                if (g_evdevs[i].fd == fd) {
                    epoll_ctl(g_epoll_fd, EPOLL_CTL_DEL, fd, NULL);
                    close(fd);
                    g_evdevs[i].fd = -1;
                    g_evdevs[i].path[0] = '\0';
                    break;
                }
            }
            if (active_evdev_count() == 0) {
                setup_x11_fallback_if_needed();
            }
            break;
        }
        if (n != (ssize_t)sizeof(ev)) break;

        uint16_t type = ev.type;
        uint16_t code = ev.code;
        int32_t value = ev.value;
        /* Immediately scrub raw event struct from stack */
        explicit_bzero(&ev, sizeof(ev));

        if (type == EV_KEY) {
            if (code >= 0x110 && code <= 0x11f) {
                /* Pointer button event (classified by code, works on hybrid mice like Logitech G502 X LS) */
                code = (code == BTN_LEFT) ? 1 : (code == BTN_RIGHT) ? 2 : (code == BTN_MIDDLE) ? 3 : 4;
                if (value == 1) {
                    if (code == 1)      { g_clicks_left++;   broadcast_line("L\n"); }
                    else if (code == 2) { g_clicks_right++;  broadcast_line("R\n"); }
                    else if (code == 3) { g_clicks_middle++; broadcast_line("M\n"); }
                    else                { g_clicks_extra++;  broadcast_line("E\n"); }
                } else if (value == 0) {
                    broadcast_line("c\n");
                }
            } else if (code >= 1 && code <= 248) {
                /* Erase specific key identity immediately */
                code = 0;
                if (value == 1) {
                    /* Initial press ONLY (value == 2 autorepeat is ignored!) */
                    g_keys_total++;
                    if (g_keys_held < 64) g_keys_held++;
                    char line[32];
                    snprintf(line, sizeof(line), "K %u\n", g_keys_held);
                    broadcast_line(line);
                } else if (value == 0) {
                    if (g_keys_held > 0) g_keys_held--;
                    char line[32];
                    snprintf(line, sizeof(line), "k %u\n", g_keys_held);
                    broadcast_line(line);
                }
            }
        } else if (type == EV_REL && (code == REL_WHEEL || code == REL_HWHEEL)) {
            code = 0;
            if (value != 0) {
                g_scroll_total++;
                broadcast_line("S\n");
            }
        }
    }
}

static void process_x11_events(void) {
    if (!g_x11_dpy) return;
    while (XPending(g_x11_dpy) > 0) {
        XEvent ev;
        XNextEvent(g_x11_dpy, &ev);
        if (ev.xcookie.type == GenericEvent && ev.xcookie.extension == g_xi_opcode &&
            XGetEventData(g_x11_dpy, &ev.xcookie)) {
            XIRawEvent *raw = (XIRawEvent *)ev.xcookie.data;
            int evtype = ev.xcookie.evtype;
            int detail = raw ? raw->detail : 0;

            if (evtype == XI_RawKeyPress && detail >= 8 && detail < 256) {
                uint8_t mask = (uint8_t)(1U << (detail & 7));
                bool was_held = (g_x11_held_bitmap[detail >> 3] & mask) != 0;
                g_x11_held_bitmap[detail >> 3] |= mask;
                detail = 0; /* Scrub keycode */
                if (!was_held) {
                    g_keys_total++;
                    if (g_keys_held < 64) g_keys_held++;
                    char line[32];
                    snprintf(line, sizeof(line), "K %u\n", g_keys_held);
                    broadcast_line(line);
                }
            } else if (evtype == XI_RawKeyRelease && detail >= 8 && detail < 256) {
                uint8_t mask = (uint8_t)(1U << (detail & 7));
                if (g_x11_held_bitmap[detail >> 3] & mask) {
                    g_x11_held_bitmap[detail >> 3] &= (uint8_t)~mask;
                    if (g_keys_held > 0) g_keys_held--;
                    char line[32];
                    snprintf(line, sizeof(line), "k %u\n", g_keys_held);
                    broadcast_line(line);
                }
                detail = 0;
            } else if (evtype == XI_RawButtonPress) {
                if (detail == 1)      { g_clicks_left++;   broadcast_line("L\n"); }
                else if (detail == 2) { g_clicks_middle++; broadcast_line("M\n"); }
                else if (detail == 3) { g_clicks_right++;  broadcast_line("R\n"); }
                else if (detail >= 4 && detail <= 7) { g_scroll_total++; broadcast_line("S\n"); }
                else                  { g_clicks_extra++;  broadcast_line("E\n"); }
            } else if (evtype == XI_RawButtonRelease) {
                if (detail < 4 || detail > 7) {
                    broadcast_line("c\n");
                }
            }
            XFreeEventData(g_x11_dpy, &ev.xcookie);
        }
    }
}

int main(int argc, char **argv) {
    const char *sock_path = NULL;
    bool exit_on_disconnect = false;
    bool accepted_client = false;
    mode_t sock_mode = 0600;
    char default_sock[256] = {0};

    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--socket") == 0 && i + 1 < argc) {
            sock_path = argv[++i];
        } else if (strcmp(argv[i], "--mode") == 0 && i + 1 < argc) {
            sock_mode = (mode_t)strtoul(argv[++i], NULL, 8);
        } else if (strcmp(argv[i], "--exit-on-disconnect") == 0) {
            exit_on_disconnect = true;
        }
    }

    if (!sock_path) {
        const char *xdg = getenv("XDG_RUNTIME_DIR");
        if (xdg && *xdg) {
            snprintf(default_sock, sizeof(default_sock), "%s/just_another_overlay_window.sock", xdg);
        } else {
            snprintf(default_sock, sizeof(default_sock), "/tmp/just_another_overlay_window_%u.sock", (unsigned)getuid());
        }
        sock_path = default_sock;
    }

    signal(SIGINT, handle_sig);
    signal(SIGTERM, handle_sig);
    signal(SIGPIPE, SIG_IGN);

    for (int i = 0; i < MAX_EVDEV_FDS; i++) g_evdevs[i].fd = -1;
    for (int i = 0; i < MAX_CLIENTS; i++) g_clients[i] = -1;

    g_epoll_fd = epoll_create1(EPOLL_CLOEXEC);
    if (g_epoll_fd < 0) {
        perror("epoll_create1");
        return 1;
    }

    /* Setup local UNIX Domain Socket (100% offline, zero TCP/IP) */
    g_server_fd = socket(AF_UNIX, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
    if (g_server_fd < 0) {
        perror("socket(AF_UNIX)");
        return 1;
    }

    struct sockaddr_un addr;
    memset(&addr, 0, sizeof(addr));
    addr.sun_family = AF_UNIX;
    if (strlen(sock_path) >= sizeof(addr.sun_path)) {
        fprintf(stderr, "Socket path too long: %s\n", sock_path);
        return 1;
    }
    snprintf(addr.sun_path, sizeof(addr.sun_path), "%s", sock_path);

    /* On simultaneous startup, a connect-and-close probe would look like
       the first and last client of an --exit-on-disconnect helper. Elect
       one owner per user socket before probing or removing a stale socket.
       Keep the inode stable across restarts. The kernel releases the lock
       on exit, including after a crash. */
    int owner_fd = -1;
    if (exit_on_disconnect) {
        char lock_path[sizeof(addr.sun_path) + sizeof(".lock")];
        snprintf(lock_path, sizeof(lock_path), "%s.lock", sock_path);
        owner_fd = open(lock_path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0600);
        if (owner_fd < 0) {
            perror("open(metrics lock)");
            return 1;
        }
        if (flock(owner_fd, LOCK_EX | LOCK_NB) < 0) {
            if (errno == EWOULDBLOCK) return 0;
            perror("flock(metrics lock)");
            return 1;
        }
    }

    /* Stay compatible with a running service or earlier helper. */
    int test_fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (test_fd >= 0) {
        if (connect(test_fd, (struct sockaddr *)&addr, sizeof(addr)) == 0) {
            close(test_fd);
            close(g_server_fd);
            close(g_epoll_fd);
            return 0;
        }
        close(test_fd);
    }

    unlink(sock_path);
    if (bind(g_server_fd, (struct sockaddr *)&addr, sizeof(addr)) < 0) {
        perror("bind(AF_UNIX)");
        return 1;
    }
    chmod(sock_path, sock_mode);
    if (listen(g_server_fd, 8) < 0) {
        perror("listen");
        unlink(sock_path);
        return 1;
    }

    struct epoll_event sev;
    memset(&sev, 0, sizeof(sev));
    sev.events = EPOLLIN;
    sev.data.fd = g_server_fd;
    epoll_ctl(g_epoll_fd, EPOLL_CTL_ADD, g_server_fd, &sev);

    /* Watch /dev/input for hotplugged keyboards & wireless mice */
    g_inotify_fd = inotify_init1(IN_NONBLOCK | IN_CLOEXEC);
    if (g_inotify_fd >= 0) {
        inotify_add_watch(g_inotify_fd, "/dev/input", IN_CREATE | IN_ATTRIB);
        struct epoll_event iev;
        memset(&iev, 0, sizeof(iev));
        iev.events = EPOLLIN;
        iev.data.fd = g_inotify_fd;
        epoll_ctl(g_epoll_fd, EPOLL_CTL_ADD, g_inotify_fd, &iev);
    }

    scan_evdev_directory();

    struct epoll_event events[32];
    time_t last_rescan = time(NULL);
    struct timespec started;
    clock_gettime(CLOCK_MONOTONIC, &started);

    while (g_running) {
        int nfds = epoll_wait(g_epoll_fd, events, 32, 3000);
        if (nfds < 0) {
            if (errno == EINTR) continue;
            break;
        }

        for (int i = 0; i < nfds; i++) {
            int fd = events[i].data.fd;
            if (fd == g_server_fd) {
                while (1) {
                    int cfd = accept4(g_server_fd, NULL, NULL, SOCK_NONBLOCK | SOCK_CLOEXEC);
                    if (cfd < 0) break;
                    int slot = -1;
                    for (int c = 0; c < MAX_CLIENTS; c++) {
                        if (g_clients[c] < 0) { slot = c; break; }
                    }
                    if (slot < 0) {
                        close(cfd);
                    } else {
                        g_clients[slot] = cfd;
                        accepted_client = true;
                        struct epoll_event cev;
                        memset(&cev, 0, sizeof(cev));
                        cev.events = EPOLLIN | EPOLLRDHUP | EPOLLHUP;
                        cev.data.fd = cfd;
                        epoll_ctl(g_epoll_fd, EPOLL_CTL_ADD, cfd, &cev);
                        send_welcome_snapshot(cfd);
                    }
                }
            } else if (fd == g_inotify_fd) {
                char ibuf[512];
                while (read(g_inotify_fd, ibuf, sizeof(ibuf)) > 0) {}
                scan_evdev_directory();
            } else if (fd == g_x11_fd) {
                process_x11_events();
            } else {
                bool is_client = false;
                for (int c = 0; c < MAX_CLIENTS; c++) {
                    if (g_clients[c] == fd) {
                        is_client = true;
                        char drain[64];
                        ssize_t r = recv(fd, drain, sizeof(drain), MSG_DONTWAIT);
                        if (r == 0 || (r < 0 && errno != EAGAIN && errno != EWOULDBLOCK) ||
                            (events[i].events & (EPOLLHUP | EPOLLRDHUP | EPOLLERR))) {
                            close_client(c);
                        }
                        break;
                    }
                }
                if (!is_client) {
                    process_evdev_fd(fd);
                }
            }
        }

        /* Only the per-user helper opts in. Check the full batch so a second
           window keeps its counter even if the launching window closes. */
        if (exit_on_disconnect) {
            bool connected = false;
            for (int i = 0; i < MAX_CLIENTS; i++) {
                if (g_clients[i] >= 0) { connected = true; break; }
            }
            struct timespec now_mono;
            clock_gettime(CLOCK_MONOTONIC, &now_mono);
            if (!connected && (accepted_client || now_mono.tv_sec - started.tv_sec >= 10))
                break;
        }

        time_t now = time(NULL);
        if (active_evdev_count() == 0 && (now - last_rescan) >= 5) {
            last_rescan = now;
            scan_evdev_directory();
        }
    }

    teardown_x11_fallback();
    for (int i = 0; i < MAX_CLIENTS; i++) close_client(i);
    for (int i = 0; i < MAX_EVDEV_FDS; i++) {
        if (g_evdevs[i].fd >= 0) close(g_evdevs[i].fd);
    }
    if (g_inotify_fd >= 0) close(g_inotify_fd);
    if (g_server_fd >= 0) close(g_server_fd);
    if (g_epoll_fd >= 0) close(g_epoll_fd);
    unlink(sock_path);
    if (owner_fd >= 0) close(owner_fd);
    return 0;
}
