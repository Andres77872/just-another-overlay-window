CC      ?= gcc
CFLAGS  ?= -O2 -Wall -Wextra -std=c17
BINDIR  := ../bin

all: $(BINDIR)/x11_overlay_helper $(BINDIR)/overlay_metrics_daemon

$(BINDIR):
	mkdir -p $(BINDIR)

$(BINDIR)/x11_overlay_helper: x11_overlay_helper.c | $(BINDIR)
	$(CC) $(CFLAGS) -o $@ $< -lX11 -lXext

$(BINDIR)/overlay_metrics_daemon: overlay_metrics_daemon.c | $(BINDIR)
	$(CC) $(CFLAGS) -o $@ $< -lX11 -lXi

clean:
	rm -f $(BINDIR)/x11_overlay_helper $(BINDIR)/overlay_metrics_daemon

.PHONY: all clean
