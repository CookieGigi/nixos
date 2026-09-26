CADDY_IMAGE := zot.cookiegigi.com/caddy-cloudflare:2.11.4

.PHONY: caddy
caddy:
	podman build -t $(CADDY_IMAGE) caddy
	podman push --digestfile caddy-cloudflare.digest $(CADDY_IMAGE)
