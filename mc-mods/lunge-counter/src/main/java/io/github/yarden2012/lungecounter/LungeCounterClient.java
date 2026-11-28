package io.github.yarden2012.lungecounter;

import net.fabricmc.api.ClientModInitializer;
import net.fabricmc.fabric.api.client.event.lifecycle.v1.ClientTickEvents;
import net.fabricmc.fabric.api.client.rendering.v1.hud.HudElementRegistry;
import net.fabricmc.fabric.api.client.rendering.v1.hud.HudStatusBarHeightRegistry;
import net.fabricmc.fabric.api.client.rendering.v1.hud.VanillaHudElements;
import net.minecraft.resources.Identifier;

public class LungeCounterClient implements ClientModInitializer {
	public static final String MOD_ID = "lungecounter";
	public static final Identifier HUD_ID = Identifier.fromNamespaceAndPath(MOD_ID, "lunge_count");

	@Override
	public void onInitializeClient() {
		ClientTickEvents.END_CLIENT_TICK.register(LungeHud::tick);

		// Sit in its own row directly above the hunger bar; registering a height pushes the air bubbles up.
		HudElementRegistry.attachElementAfter(VanillaHudElements.FOOD_BAR, HUD_ID, LungeHud::extractRenderState);
		HudStatusBarHeightRegistry.addRight(HUD_ID, LungeHud::statusBarHeight);
	}
}
