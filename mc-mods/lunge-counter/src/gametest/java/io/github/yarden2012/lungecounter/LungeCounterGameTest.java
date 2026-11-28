package io.github.yarden2012.lungecounter;

import java.util.Objects;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

import io.github.yarden2012.lungecounter.mixin.FoodDataAccessor;
import net.fabricmc.fabric.api.client.gametest.v1.FabricClientGameTest;
import net.fabricmc.fabric.api.client.gametest.v1.context.ClientGameTestContext;
import net.fabricmc.fabric.api.client.gametest.v1.context.TestServerContext;
import net.fabricmc.fabric.api.client.gametest.v1.context.TestSingleplayerContext;
import net.minecraft.network.chat.Component;
import net.minecraft.server.MinecraftServer;
import net.minecraft.server.level.ServerPlayer;
import net.minecraft.world.food.FoodData;
import net.minecraft.world.item.enchantment.EnchantmentHelper;

/**
 * Launches the real game, gives the player a Lunge III spear and fires real lunges (through vanilla's own enchantment
 * code) until the game refuses, checking the HUD counts down to exactly zero along the way.
 */
public class LungeCounterGameTest implements FabricClientGameTest {
	private static final Logger LOGGER = LoggerFactory.getLogger("lungecounter-gametest");
	private static final int LUNGE_LEVEL = 3;
	private static final int DRAIN_TICKS = 5;

	@Override
	public void runTest(ClientGameTestContext context) {
		try (TestSingleplayerContext singleplayer = context.worldBuilder().create()) {
			singleplayer.getClientLevel().waitForChunksRender();
			TestServerContext server = singleplayer.getServer();

			server.runCommand("gamemode survival @a");
			server.runCommand("difficulty normal");
			context.waitTicks(DRAIN_TICKS);
			assertHud(context, null, "no spear held");

			server.runCommand("item replace entity @a weapon.mainhand with "
					+ "minecraft:iron_spear[minecraft:enchantments={\"minecraft:lunge\":" + LUNGE_LEVEL + "}]");
			context.waitTicks(DRAIN_TICKS);

			int predicted = server.computeOnServer(LungeCounterGameTest::predictedLunges);
			LOGGER.info("Start: {}, predicted lunges: {}", server.computeOnServer(LungeCounterGameTest::describe), predicted);
			assertHud(context, "Lunges: " + predicted, "start");
			context.takeScreenshot("lunge-counter-start");

			int fired = 0;

			while (fired <= predicted && server.computeOnServer(LungeCounterGameTest::lunge)) {
				fired++;
				context.waitTicks(DRAIN_TICKS);
				LOGGER.info("Lunge {} fired, now {}", fired, server.computeOnServer(LungeCounterGameTest::describe));
				assertHud(context, "Lunges: " + (predicted - fired), "after lunge " + fired);

				if (predicted - fired == 2) {
					context.takeScreenshot("lunge-counter-low");
				}
			}

			context.takeScreenshot("lunge-counter-empty");

			if (fired != predicted) {
				throw new AssertionError("HUD predicted " + predicted + " lunges but the game allowed " + fired);
			}

			LOGGER.info("The game allowed exactly the {} lunges the HUD predicted", fired);

			server.runCommand("gamemode creative @a");
			context.waitTicks(DRAIN_TICKS);
			assertHud(context, null, "creative mode");
		}
	}

	private static ServerPlayer player(MinecraftServer server) {
		return server.getPlayerList().getPlayers().getFirst();
	}

	private static int predictedLunges(MinecraftServer server) {
		FoodData food = player(server).getFoodData();
		return LungeMath.countLunges(food.getFoodLevel(), food.getSaturationLevel(),
				((FoodDataAccessor) food).lungecounter$getExhaustionLevel(), LUNGE_LEVEL, false);
	}

	/** Runs vanilla's post-jab enchantment effects; returns whether Lunge actually fired (cost exhaustion). */
	private static boolean lunge(MinecraftServer server) {
		ServerPlayer player = player(server);
		FoodDataAccessor food = (FoodDataAccessor) player.getFoodData();
		float before = food.lungecounter$getExhaustionLevel();
		EnchantmentHelper.doPostPiercingAttackEffects(player.level(), player);
		return food.lungecounter$getExhaustionLevel() != before;
	}

	private static String describe(MinecraftServer server) {
		FoodData food = player(server).getFoodData();
		return "food=" + food.getFoodLevel() + " saturation=" + food.getSaturationLevel()
				+ " exhaustion=" + ((FoodDataAccessor) food).lungecounter$getExhaustionLevel();
	}

	private static void assertHud(ClientGameTestContext context, String expected, String when) {
		String actual = context.computeOnClient(client -> {
			Component text = LungeHud.currentText();
			return text != null ? text.getString() : null;
		});

		if (!Objects.equals(expected, actual)) {
			throw new AssertionError("HUD at " + when + ": expected " + expected + " but was " + actual);
		}
	}
}
