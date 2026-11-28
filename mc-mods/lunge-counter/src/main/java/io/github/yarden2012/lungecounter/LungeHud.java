package io.github.yarden2012.lungecounter;

import org.jetbrains.annotations.Nullable;

import io.github.yarden2012.lungecounter.mixin.FoodDataAccessor;
import it.unimi.dsi.fastutil.objects.Object2IntMap;
import net.fabricmc.fabric.api.client.rendering.v1.hud.HudStatusBarHeightRegistry;
import net.minecraft.client.DeltaTracker;
import net.minecraft.client.Minecraft;
import net.minecraft.client.gui.Font;
import net.minecraft.client.gui.GuiGraphicsExtractor;
import net.minecraft.client.player.LocalPlayer;
import net.minecraft.client.server.IntegratedServer;
import net.minecraft.core.Holder;
import net.minecraft.core.component.DataComponents;
import net.minecraft.network.chat.Component;
import net.minecraft.server.level.ServerPlayer;
import net.minecraft.world.Difficulty;
import net.minecraft.world.entity.player.Player;
import net.minecraft.world.food.FoodData;
import net.minecraft.world.item.ItemStack;
import net.minecraft.world.item.enchantment.Enchantment;
import net.minecraft.world.item.enchantment.Enchantments;

/** The "Lunges: N" line drawn above the hunger bar while a Lunge spear is in the main hand. */
public final class LungeHud {
	private static final int ROW_HEIGHT = 10;
	/** Vanilla draws the hunger bar ending 91 pixels right of the screen centre. */
	private static final int FOOD_BAR_RIGHT = 91;

	private static final int COLOR_NORMAL = 0xFFFFFFFF;
	private static final int COLOR_LOW = 0xFFFFFF55;
	private static final int COLOR_NONE = 0xFFFF5555;
	private static final int COLOR_BLOCKED = 0xFFAAAAAA;
	private static final int LOW_THRESHOLD = 3;

	/** Recomputed every client tick; null while there is nothing to show. */
	private static @Nullable Line line;

	private record Line(Component text, int color) {
	}

	private LungeHud() {
	}

	static void tick(Minecraft client) {
		line = computeLine(client);
	}

	/** The text currently shown, for the in-game test. */
	static @Nullable Component currentText() {
		Line current = line;
		return current != null ? current.text() : null;
	}

	static int statusBarHeight(Player player) {
		return line != null ? ROW_HEIGHT : 0;
	}

	static void extractRenderState(GuiGraphicsExtractor graphics, DeltaTracker deltaTracker) {
		Line current = line;

		if (current == null) {
			return;
		}

		Font font = Minecraft.getInstance().font;
		int right = graphics.guiWidth() / 2 + FOOD_BAR_RIGHT;
		int top = graphics.guiHeight() - HudStatusBarHeightRegistry.getHeight(LungeCounterClient.HUD_ID);
		graphics.text(font, current.text(), right - font.width(current.text()), top + 1, current.color(), true);
	}

	private static @Nullable Line computeLine(Minecraft client) {
		LocalPlayer player = client.player;

		// Vanilla only draws the hunger bar in survival and adventure, and a lunge never fires while riding.
		if (player == null || client.gameMode == null || !client.gameMode.canHurtPlayer() || player.isPassenger()) {
			return null;
		}

		// The server applies Lunge from the weapon (main hand) item when it makes a piercing (jab) attack.
		int lungeLevel = lungeLevel(player.getWeaponItem());

		if (lungeLevel <= 0) {
			return null;
		}

		FoodData food = player.getFoodData();
		float exhaustion = LungeMath.WORST_CASE_EXHAUSTION;
		ServerPlayer serverPlayer = integratedServerPlayer(client, player);

		if (serverPlayer != null) {
			// Singleplayer: read the server's own hunger state so the count is exact.
			food = serverPlayer.getFoodData();
			exhaustion = ((FoodDataAccessor) food).lungecounter$getExhaustionLevel();
		}

		boolean peaceful = player.level().getDifficulty() == Difficulty.PEACEFUL;
		int lunges = LungeMath.countLunges(food.getFoodLevel(), food.getSaturationLevel(), exhaustion, lungeLevel, peaceful);
		String count = lunges == LungeMath.UNLIMITED ? "∞" : Integer.toString(lunges);

		if (player.isInWater()) {
			return new Line(Component.translatable("hud.lungecounter.in_water", count), COLOR_BLOCKED);
		}

		if (player.isFallFlying()) {
			return new Line(Component.translatable("hud.lungecounter.gliding", count), COLOR_BLOCKED);
		}

		return new Line(Component.translatable("hud.lungecounter.count", count), colorFor(lunges));
	}

	private static int colorFor(int lunges) {
		if (lunges == 0) {
			return COLOR_NONE;
		}

		return lunges <= LOW_THRESHOLD ? COLOR_LOW : COLOR_NORMAL;
	}

	/** Lunge level on a spear-like item, or 0 if it has no Lunge or can't make piercing attacks. */
	private static int lungeLevel(ItemStack stack) {
		if (stack.isEmpty() || !stack.has(DataComponents.PIERCING_WEAPON)) {
			return 0;
		}

		for (Object2IntMap.Entry<Holder<Enchantment>> entry : stack.getEnchantments().entrySet()) {
			if (entry.getKey().is(Enchantments.LUNGE)) {
				return entry.getIntValue();
			}
		}

		return 0;
	}

	private static @Nullable ServerPlayer integratedServerPlayer(Minecraft client, LocalPlayer player) {
		IntegratedServer server = client.getSingleplayerServer();
		return server != null ? server.getPlayerList().getPlayer(player.getUUID()) : null;
	}
}
