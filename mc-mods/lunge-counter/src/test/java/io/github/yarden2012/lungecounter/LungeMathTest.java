package io.github.yarden2012.lungecounter;

import static io.github.yarden2012.lungecounter.LungeMath.UNLIMITED;
import static io.github.yarden2012.lungecounter.LungeMath.WORST_CASE_EXHAUSTION;
import static io.github.yarden2012.lungecounter.LungeMath.countLunges;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

import org.junit.jupiter.api.Test;

class LungeMathTest {
	@Test
	void tooHungryOrNoEnchantmentMeansNoLunges() {
		assertEquals(0, countLunges(6, 5.0F, 0.0F, 3, false));
		assertEquals(0, countLunges(0, 0.0F, 0.0F, 1, false));
		assertEquals(0, countLunges(20, 5.0F, 0.0F, 0, false));
		assertEquals(0, countLunges(6, 0.0F, 0.0F, 1, true));
	}

	@Test
	void peacefulNeverRunsOut() {
		assertEquals(UNLIMITED, countLunges(7, 0.0F, 4.0F, 3, true));
	}

	@Test
	void lungeOneFromFullFoodNoSaturation() {
		// Exhaustion exactly 4 does not drain, so starting from 0 the first lunge is free.
		assertEquals(15, countLunges(20, 0.0F, 0.0F, 1, false));
		assertEquals(14, countLunges(20, 0.0F, WORST_CASE_EXHAUSTION, 1, false));
	}

	@Test
	void lungeThreeFromFullFoodNoSaturation() {
		// Food at each lunge: 20, 18, 15, 12, 9 -> then 6.
		assertEquals(5, countLunges(20, 0.0F, 0.0F, 3, false));
	}

	@Test
	void saturationIsSpentBeforeFood() {
		// Fresh spawn (20 food, 5 saturation): two lunges use up the saturation, then 20, 17, 14, 11, 8 -> 5.
		assertEquals(7, countLunges(20, 5.0F, 0.0F, 3, false));
	}

	@Test
	void partialSaturationCostsAWholeDrainStep() {
		assertEquals(16, countLunges(20, 0.5F, 0.0F, 1, false));
	}

	@Test
	void lastLungeHappensAtExactlySevenFood() {
		assertEquals(1, countLunges(7, 0.0F, WORST_CASE_EXHAUSTION, 1, false));
	}

	@Test
	void exhaustionIsCappedAtForty() {
		// Level 255 adds 1020 exhaustion but the pool caps at 40: nine food per lunge, 20 -> 11 -> 2.
		assertEquals(2, countLunges(20, 0.0F, 0.0F, 255, false));
	}

	@Test
	void unknownExhaustionFallsBackToWorstCase() {
		assertEquals(countLunges(18, 2.5F, WORST_CASE_EXHAUSTION, 2, false), countLunges(18, 2.5F, Float.NaN, 2, false));
	}

	@Test
	void worstCaseIsNeverMoreAndAtMostOneShort() {
		for (int level = 1; level <= 3; level++) {
			for (int food = 0; food <= 20; food++) {
				for (float saturation = 0.0F; saturation <= food; saturation += 0.5F) {
					int worstCase = countLunges(food, saturation, WORST_CASE_EXHAUSTION, level, false);

					for (float exhaustion = 0.0F; exhaustion <= 4.0F; exhaustion += 0.25F) {
						int exact = countLunges(food, saturation, exhaustion, level, false);
						String state = "food=" + food + " sat=" + saturation + " exh=" + exhaustion + " lvl=" + level;
						assertTrue(exact >= worstCase, state);
						assertTrue(exact <= worstCase + 1, state);
					}
				}
			}
		}
	}
}
