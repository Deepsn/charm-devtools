/// <reference types="@rbxts/types/plugin" />

import { listen, trigger } from "@rbxts/charm";
import { createBridge } from "@rbxts/charm-devtools";
import { mount } from "@rbxts/vide";
import { App } from "app";
import { setDependents } from "atoms/dependents";
import { addToHistory } from "atoms/history";
import { enabled } from "atoms/plugin";
import { IS_A_DEV, IS_DEV, IS_RUNNING } from "constants/core";
import { ICONS } from "constants/icons";
import { logger } from "lib/logger";
import { setPlugin } from "lib/studio";
import { seedTestState } from "utils/seed";

setPlugin(plugin);

const toolbar = plugin.CreateToolbar("Charm DevTools");
const button = toolbar.CreateButton("Open devtools", "", ICONS.stacks);

const widget = plugin.CreateDockWidgetPluginGuiAsync(
	"charm-devtools",
	new DockWidgetPluginGuiInfo(Enum.InitialDockState.Float, false, false, 600, 400),
);
widget.Name = "Charm DevTools";
widget.ZIndexBehavior = Enum.ZIndexBehavior.Sibling;

const bridge = IS_RUNNING ? createBridge(addToHistory, setDependents) : undefined;

let unmount: (() => void) | undefined;

button.Click.Connect(() => enabled((prev) => !prev));
(widget as unknown as { BindToClose(callback: () => void): void }).BindToClose(() => enabled(false));

if (IS_A_DEV(plugin) && IS_DEV(plugin) && !IS_RUNNING) {
	enabled(true);
	seedTestState();
}

const disposeEnabled = listen(enabled, (isEnabled) => {
	widget.Enabled = isEnabled;
	button.SetActive(isEnabled);

	if (isEnabled) {
		unmount ??= mount(() => App(), widget);
	} else {
		unmount?.();
		unmount = undefined;
	}
});

plugin.Unloading.Connect(() => {
	enabled(false);
	trigger(enabled);

	bridge?.dispose();
	disposeEnabled();

	unmount?.();
	widget.Destroy();
});

if (IS_A_DEV(plugin)) {
	logger.debug("charm-devtools running");
}
