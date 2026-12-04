# Kitchen inventory web app

The `~/Projects/ai-chef` inventory web app runs locally with `npm run inventory` on the laptop (Node.js is already installed). It serves port 3000 on all IPv4 interfaces, so a phone on the home Wi-Fi can open `http://192.168.1.14:3000` (the address may change; use the URL printed on startup).

`modules/desktop/networks/wifi-home.nix` permits inbound TCP port 3000 on `wlp0s20f3` from `192.168.1.0/24` only. Changes to this rule require an approved NixOS rebuild for `xps`. If the laptop changes Wi-Fi interface or the home subnet changes, update the rule. Phone and laptop must be on the same LAN without client isolation; mobile data or a guest network will not work.

The app has no authentication. Its `inventory.md` stays private on disk, but anyone allowed onto this Wi-Fi subnet can view and change the inventory while the app runs. Stop the server when finished and do not forward port 3000 from the router. Using another Wi-Fi with the same subnet does not distinguish it from the home network; avoid running the app on untrusted Wi-Fi.
