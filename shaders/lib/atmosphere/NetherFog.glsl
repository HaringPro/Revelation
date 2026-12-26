#if !defined INCLUDE_LIB_ATMOSPHERE_NETHER_FOG
#define INCLUDE_LIB_ATMOSPHERE_NETHER_FOG

#include "/lib/atmosphere/FogMedium.glsl"

//================================================================================================//

float CalculateFogDensity(vec3 feetPlayerPos) {
	vec3 worldPos = FeetPlayerToWorldPos(feetPlayerPos);

	float density = exp2(abs(worldPos.y - 64.0) * -rcp(32.0));
	vec3 windOffset = vec3(0.01, 0.02, 0.01) * frameTimeCounter;

	vec3 noisePos = worldPos * vec3(0.04, 0.02, 0.04);
	noisePos.xz -= sqr(noisePos.y * 0.25);
	noisePos -= windOffset;

	float shape = texture(noisetex, noisePos.xz * 0.1).z;

	vec3 curlNoise = texture(curlNoise3D, noisePos * 2.0 + windOffset).xyz;
	noisePos += curlNoise * shape;

	float erosion = texture(baseNoiseTex, noisePos - windOffset).x;
	density *= 1.0 - shape - erosion;

	return sqr(saturate(density)) + 0.005;
}

//================================================================================================//

mat2x3 RaymarchNetherFog(vec3 startFeetPlayerPos, vec3 endFeetPlayerPos, float dither, uint steps) {
	float rayLength = sdot(endFeetPlayerPos - startFeetPlayerPos);
	float norm = inversesqrt(rayLength);
	rayLength *= norm;

	vec3 worldDir = (endFeetPlayerPos - startFeetPlayerPos) * norm;

	float maxDist = min(128.0, lodRenderDist);
	rayLength = min(rayLength, maxDist);

	float stepCount = float(steps);
	float stepInverse = rcp(stepCount);

	vec3 scattering = vec3(0.0);
	vec3 transmittance = vec3(1.0);

	for (float i = 0.0; i < stepCount; ++i) {
		vec2 t01 = vec2(i, i + 1.0) * stepInverse;

		// Quadratic spacing gives short steps near the eye.
		t01 *= t01;
		t01 *= rayLength;

		float t = mix(t01.x, t01.y, dither);
		float dt = t01.y - t01.x;

		vec3 feetPlayerPos = startFeetPlayerPos + worldDir * t;

		float stepDensity = CalculateFogDensity(feetPlayerPos);

		FogMedium medium = FogMedium(vec3(stepDensity), netherColorCustom * stepDensity);
		vec3 stepIntegral = IntegrateFogStep(medium, dt, transmittance);
		scattering += medium.scattering * stepIntegral;

		if (dot(transmittance, vec3(1.0)) < 1e-3) break;
	}

	return mat2x3(scattering, transmittance);
}

#endif // INCLUDE_LIB_ATMOSPHERE_NETHER_FOG
