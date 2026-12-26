#if !defined INCLUDE_LIB_WATER_WATER_WAVE
#define INCLUDE_LIB_WATER_WATER_WAVE

const mat2 goldenRotate = mat2(cos(goldenAngle), -sin(goldenAngle), sin(goldenAngle), cos(goldenAngle));

float FilteredWaveNoise(vec2 coord) {
	#ifdef PASS_SHADOW
		// The wave field stretches twice as fast along Y. Use two bilinear
		// samples for a cubic B-spline along that axis in the shadow pass.
		float sizeY = float(textureSize(noisetex, 0).y);
		float y = coord.y * sizeY - 0.5;
		vec4 w = cubic(fract(y));
		vec2 weights = w.xz + w.yw;
		vec2 rows = (floor(y) + vec2(-0.5, 1.5) + w.yw / weights) / sizeY;
		vec2 values = vec2(textureLod(noisetex, vec2(coord.x, rows.x), 0.0).z,
		                   textureLod(noisetex, vec2(coord.x, rows.y), 0.0).z);
		return dot(weights, values);
	#else
		return textureBicubic(noisetex, coord).z;
	#endif
}

float FetchNoise(vec2 coord, float t, bool filtered) {
	coord.y = coord.y * 2.0 + t;
	float noise = filtered ? FilteredWaveNoise(coord) : textureLod(noisetex, coord, 0.0).z;
	return sqr(1.0 - noise);
}

float CalculateWaterHeight(vec2 worldXZ, bool filtered) {
	#if RENDER_MODE == 1
		float waveTime = 0.02 * WATER_WAVE_SPEED * frameTimeCounter;
	#else
		float waveTime = 0.0;
	#endif
	vec2 pos = 0.0075 * worldXZ;
	float lfNoise = textureLod(noisetex, pos * 0.2 + waveTime * 0.1, 0.0).z;
	float waveHeight = WATER_WAVE_HEIGHT * 0.4 * (saturate(lfNoise * 2.0 - 0.75) * 0.75 + 0.25);
	pos += lfNoise * 0.05;

	float waves = FetchNoise(pos, waveTime, filtered);

	pos = goldenRotate * (1.75 * pos) + waves * 0.03;
	waveTime *= 1.25;
	waves += FetchNoise(pos, waveTime, filtered) * 0.75;

	pos = goldenRotate * (1.75 * pos) + waves * 0.03;
	waveTime *= 1.25;
	waves += FetchNoise(pos, waveTime, filtered) * 0.15;

	pos = goldenRotate * (1.5 * pos);
	waves += FetchNoise(pos, waveTime, false) * 0.1;

	return waveHeight * waves;
}

//================================================================================================//

vec3 CalculateWaterTangentNormal(vec2 worldXZ) {
	#ifdef PASS_SHADOW
		const float delta = 0.08;
	#else
		const float delta = 0.05;
	#endif

	float height0 = CalculateWaterHeight(worldXZ, true);
	float height1 = CalculateWaterHeight(worldXZ + vec2(delta, 0.0), true);
	float height2 = CalculateWaterHeight(worldXZ + vec2(0.0, delta), true);

	vec2 waveNormal = vec2(height0 - height1, height0 - height2);
	float scale = delta;
	#ifndef PASS_SHADOW
		// Shadow convergence differentiates the normal itself.
		scale *= 1.0 + dot(fwidth(worldXZ), vec2(0.25));
	#endif
	return normalize(vec3(waveNormal, scale));
}

vec3 CalculateWaterTangentNormal(vec3 worldPos, vec3 tangentDir) {
	const uint steps = WATER_PARALLAX_SAMPLES;

	vec3 rayStep = vec3(tangentDir.xy / tangentDir.z, 1.0) * inversesqrt(steps);

	float height = CalculateWaterHeight(worldPos.xz, false);
	vec3 offset = vec3(0.0, 0.0, 1.0) + height * rayStep;

	for (uint i = 0u; i < steps && height < offset.z; ++i) {
		height = CalculateWaterHeight(worldPos.xz + offset.xy, false);
		offset += (height - offset.z) * rayStep;
	}

	return CalculateWaterTangentNormal(worldPos.xz + offset.xy);
}

vec3 CalculateWaterWorldNormal(vec3 worldPos, vec3 worldDir, mat3 tbnMatrix) {
	#ifdef WATER_PARALLAX
		vec3 tangentNormal = CalculateWaterTangentNormal(worldPos, worldDir * tbnMatrix);
	#else
		vec3 tangentNormal = CalculateWaterTangentNormal(worldPos.xz);
	#endif
	return tbnMatrix * tangentNormal;
}

#endif // INCLUDE_LIB_WATER_WATER_WAVE
