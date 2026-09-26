CADDY_IMAGE := zot.cookiegigi.com/caddy-cloudflare:2.11.4
PODMAN := podman --root "$(CURDIR)/.storage"

.PHONY: caddy
caddy:
	# Keep both temporary blobs and unpacked image layers off the root tmpfs.
	mkdir -p .tmp
	TMPDIR="$(CURDIR)/.tmp" $(PODMAN) build -t $(CADDY_IMAGE) caddy
	TMPDIR="$(CURDIR)/.tmp" $(PODMAN) push --digestfile caddy-cloudflare.digest $(CADDY_IMAGE)
