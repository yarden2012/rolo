package io.github.yarden2012.lungecounter.mixin;

import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.gen.Accessor;

import net.minecraft.world.food.FoodData;

/** Exhaustion has no getter in vanilla; this reads it from the integrated server's player in singleplayer. */
@Mixin(FoodData.class)
public interface FoodDataAccessor {
	@Accessor("exhaustionLevel")
	float lungecounter$getExhaustionLevel();
}
