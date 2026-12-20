import { defineConfig, triggers } from "cf/config";

// AyBar's website: the landing page.
// Static assets only (free, cached, not counted as Worker requests).
export default defineConfig({
	worker: {
		name: "aybar-site",
		compatibilityDate: "2026-08-22",
		assets: {
			htmlHandling: "auto-trailing-slash",
			notFoundHandling: "404-page",
		},
		triggers: [
			// DNS: a proxied AAAA 100:: record for github.com/tanguc/aybar.
			triggers.fetch({ pattern: "github.com/tanguc/aybar/*", zone: "github.com/tanguc" }),
		],
	},
});
