	local ANIM_IDS = {
		ceilingIdle = 136175726160425, -- Spiderman: idle on the ceiling
		charge      = 137914279665232, -- Leap: while charging (ground, wall, ceiling)
		wallCharge  = 112354510576428, -- SPIDERMAN-POSE: charging on a wall or ceiling
		wallIdle    = 132686105180268, -- custom wall idle
		preLand     = 119536270439692, -- SpiderMan-Stance: right before landing
		air         = 112744595521101, -- in the air while the body is tilted
		glide       = 123439549798563, -- Fly Me: gliding (hold jump in the air)
		jump        = 120525367027965, -- short-range leap jump
	}

	-- tweak here
	local MIN_REACH = 25       -- studs with a tiny charge
	local MAX_REACH = 1000     -- studs with a full charge
	local CHARGE_TIME = 1.2    -- seconds of holding for a full charge
	local LEAP_GRAVITY = 0.35  -- 1 = normal gravity during the leap (lower = floatier)
	local PRELAND_TIME = 0.9   -- LEAPS ONLY: the landing stance starts this long before touchdown (every other fall lands on the ground only)
	local SHORT_LEAP = 25      -- leaps shorter than this (studs): jump animation, no landing stance
