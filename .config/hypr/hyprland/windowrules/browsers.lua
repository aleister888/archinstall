-- History
hl.window_rule({
	match = {
		class = "^(librewolf)",
		title = "^(Catálogo)$",
	},
	tag = "+3/4",
})

-- About
hl.window_rule({
	match = {
		class = "^(firefox)",
		title = "^(Acerca de Mozilla Firefox)$",
	},
	float = true,
	center = true,
	size = { "(monitor_w*0.3)", "(monitor_h*0.35)" },
})

hl.window_rule({
	match = {
		class = "^(librewolf)",
		title = "^(About LibreWolf)$",
	},
	float = true,
	center = true,
	size = { "(monitor_w*0.3)", "(monitor_h*0.35)" },
})

-- Version Warning
hl.window_rule({
	match = {
		class = "^(firefox)",
		title = "^(You’ve launched an older version of Firefox)$",
	},
	tag = "+1/2",
})
hl.window_rule({
	match = {
		class = "^(librewolf)",
		title = "^(You’ve launched an older version of LibreWolf)$",
	},
	tag = "+1/2",
})

-- Privacy
local browsers = {
	{ class = "firefox" },
	{ class = "chromium" },
	{ class = "librewolf" },
}

for _, b in ipairs(browsers) do
	hl.window_rule({
		match = {
			class = "^(" .. b.class .. ")$",
			title = "^(.*WhatsApp.*)$",
		},
		no_screen_share = true,
	})
end

-- Unsync fullscreen state
hl.window_rule({
	match = { class = "^(firefox)$" },
	sync_fullscreen = false,
})
hl.window_rule({
	match = { class = "^(librewolf)$" },
	sync_fullscreen = false,
})
hl.window_rule({
	match = { initial_class = "^(Tor Browser)$" },
	suppress_event = "fullscreen",
	sync_fullscreen = false,
})
