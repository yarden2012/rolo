package io.github.yarden2012.lungecounter;

/**
 * Works out how many Lunge jabs a player can still make before they are too hungry to lunge.
 *
 * <p>Every number here comes from vanilla 26.1.2:
 * <ul>
 *     <li>{@code data/minecraft/enchantment/lunge.json}: each lunge applies {@code 4 * level} exhaustion, and the
 *     lunge only happens while the player's food level is at least 7.</li>
 *     <li>{@code FoodData.tick}: whenever exhaustion is above 4 it drops by 4 and the player loses one point of
 *     saturation, or one point of food once saturation is empty (food never drops on Peaceful).</li>
 *     <li>{@code FoodData.addExhaustion}: exhaustion is capped at 40.</li>
 * </ul>
 *
 * <p>This class has no Minecraft dependencies so it can be unit tested on its own.
 */
public final class LungeMath {
	/** A lunge only fires while the food level is at least this. */
	public static final int MIN_FOOD_LEVEL = 7;
	/** Exhaustion added by one lunge, per Lunge level. */
	public static final float EXHAUSTION_PER_LEVEL = 4.0F;
	/**
	 * The server never sends exhaustion to clients. Between ticks it sits somewhere from 0 to 4, so assuming 4 gives
	 * a count the player is guaranteed to reach (at most one lunge short of the real number).
	 */
	public static final float WORST_CASE_EXHAUSTION = 4.0F;
	/** Returned on Peaceful, where lunging never costs food. */
	public static final int UNLIMITED = Integer.MAX_VALUE;
	/** Upper bound on the count, so absurd saturation values from modded servers can't stall the game. */
	static final int MAX_COUNT = 999;

	private static final float EXHAUSTION_PER_POINT = 4.0F;
	private static final float MAX_EXHAUSTION = 40.0F;

	private LungeMath() {
	}

	/** Exhaustion one lunge adds at the given Lunge level. */
	public static float exhaustionPerLunge(int lungeLevel) {
		return EXHAUSTION_PER_LEVEL * lungeLevel;
	}

	/**
	 * Counts how many lunges can be made in a row, assuming nothing else (sprinting, healing, hitting mobs) drains
	 * hunger in between.
	 *
	 * @param foodLevel  current food level, 0 to 20
	 * @param saturation current saturation
	 * @param exhaustion current exhaustion; pass {@link #WORST_CASE_EXHAUSTION} when it isn't known
	 * @param lungeLevel level of the Lunge enchantment on the spear
	 * @param peaceful   whether the world is on Peaceful difficulty
	 * @return the number of lunges, or {@link #UNLIMITED}
	 */
	public static int countLunges(int foodLevel, float saturation, float exhaustion, int lungeLevel, boolean peaceful) {
		if (lungeLevel <= 0 || foodLevel < MIN_FOOD_LEVEL) {
			return 0;
		}

		if (peaceful) {
			return UNLIMITED;
		}

		if (Float.isNaN(exhaustion)) {
			exhaustion = WORST_CASE_EXHAUSTION;
		}

		exhaustion = Math.clamp(exhaustion, 0.0F, MAX_EXHAUSTION);
		float cost = exhaustionPerLunge(lungeLevel);
		int lunges = 0;

		while (foodLevel >= MIN_FOOD_LEVEL && lunges < MAX_COUNT) {
			lunges++;
			exhaustion = Math.min(exhaustion + cost, MAX_EXHAUSTION);

			// The server drains one point per tick; a jab needs a fully charged attack, so this always finishes
			// before the next lunge.
			while (exhaustion > EXHAUSTION_PER_POINT) {
				exhaustion -= EXHAUSTION_PER_POINT;

				if (saturation > 0.0F) {
					saturation = Math.max(saturation - 1.0F, 0.0F);
				} else {
					foodLevel = Math.max(foodLevel - 1, 0);
				}
			}
		}

		return lunges;
	}
}
